defmodule RescordWeb.RubyLive do
  @moduledoc """
  The page of Ruby (ADR 0069): the start of a new conversation, at
  `/o/<short name>/ruby`, and one conversation, at
  `/o/<short name>/ruby/<id>`. One LiveView holds both, so the first
  message of a new conversation patches the page and does not mount it
  again.

  The page is there only for a person whom `Rescord.Ruby.available?/2`
  lets ask Ruby. For anybody else the address answers as a page that is
  not there (`RescordWeb.NotFound`).

  The answer runs in a job of the server, and not in the page: a page
  that closes and opens again misses nothing. The page hears the reply on
  the topic of the conversation (`Rescord.Ruby.subscribe/2`): the whole
  text so far, which it turns into blocks of safe HTML, and the state of
  the reply. When the state changes, the page reads the conversation
  again, so it draws what the database holds, and two tabs of one member
  show the same thing.

  The messages are an assign, with a key for each: a conversation has a
  limit, and the page reads it whole. One `role="status"` says each change
  of the answer once.
  """

  use RescordWeb, :live_view

  alias Rescord.Ruby
  alias RescordWeb.{NotFound, RubyChatComponents, RubyMarkdown, RubyWords}

  # The last conversations that the start shows.
  @recent 3
  # The conversations beside the open one, on a wide screen.
  @beside 8
  # The things to ask that the start shows.
  @asks 4

  # The words of the buttons "Yes" and "No", as the ratings that they give.
  @ratings %{"up" => :up, "down" => :down}

  @impl true
  def mount(_params, _session, socket) do
    unless socket.assigns.ruby?, do: raise(NotFound)

    {:ok,
     socket
     |> assign(page_title: "Ruby", conversation: nil, messages: [], answer: nil, said: nil)
     |> assign(:known, MapSet.new())
     |> assign(problems: [], recent: [], beside: [], about: nil, asks: [], name_form: nil)
     |> assign(rate_problems: %{})
     |> assign(refused: nil, allowance: nil, closed?: false, settings?: Ruby.sets?(scope(socket)))
     |> assign_form("")}
  end

  @impl true
  def handle_params(%{"conversation_id" => id}, _uri, socket) do
    case Ruby.conversation(id, scope(socket)) do
      {:ok, %{} = conversation} ->
        {:noreply, open(socket, conversation)}

      _not_theirs ->
        {:noreply,
         socket
         |> put_flash(:error, "There is no such conversation.")
         |> push_navigate(to: start_path(socket))}
    end
  end

  def handle_params(params, _uri, socket) do
    %{current_user: user, organisation: organisation} = socket.assigns
    about = about(params["about"], socket)

    {:noreply,
     socket
     |> leave()
     |> assign(about: about, asks: asks(user, organisation, about))
     |> assign(page_title: "Ruby", conversation: nil, messages: [], answer: nil, said: nil)
     |> assign(:known, MapSet.new())
     |> assign(problems: [], refused: nil, closed?: false, recent: recent(socket))
     |> assign(rate_problems: %{})}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:ruby}
      data-ruby
      phx-disconnected={
        JS.remove_attribute("hidden", to: "#ruby-offline")
        |> JS.set_attribute({"disabled", ""}, to: "#ruby-send")
      }
      phx-connected={
        JS.set_attribute({"hidden", ""}, to: "#ruby-offline")
        |> JS.remove_attribute("disabled", to: "#ruby-send")
      }
    >
      <.header icon={Icons.section(:ruby)}>
        <:crumb :if={@conversation} patch={~p"/o/#{@organisation.short_name}/ruby"}>Ruby</:crumb>
        {if @conversation, do: RubyWords.title(@conversation), else: "Ruby"}
        <:subtitle :if={!@conversation}>The assistant of {@organisation.name}</:subtitle>
        <:actions :if={@conversation}>
          <.link patch={~p"/o/#{@organisation.short_name}/ruby"} data-variant="secondary">
            <.icon name="plus" /> New conversation
          </.link>
        </:actions>
      </.header>

      <RubyChatComponents.about :if={@about} about={@about} organisation={@organisation} />

      <RubyChatComponents.manage :if={@conversation} name_form={@name_form} />

      <RubyChatComponents.start
        :if={!@conversation}
        organisation={@organisation}
        asks={@asks}
        recent={@recent}
      />

      <section :if={@conversation} data-log aria-label="Conversation">
        <ol id="ruby-messages" data-chat>
          <li :for={message <- @messages} :key={message.id} id={"message-#{message.id}"}>
            <RubyChatComponents.message
              message={message}
              organisation={@organisation}
              known={@known}
              way_on?={is_nil(@answer) and is_nil(@refused) and message.id == List.last(@messages).id}
              settings?={@settings?}
              rate_problems={Map.get(@rate_problems, message.id, [])}
              drafts={@drafts}
            />
          </li>
        </ol>

        <RubyChatComponents.answer :if={@answer} answer={@answer} />

        <div id="newest" data-end></div>
      </section>

      <%!-- In the page from the start, so that a screen reader hears its first change. --%>
      <p role="status" data-quiet>{@said}</p>

      <div :if={@refused || @problems != []} data-problem>
        <RubyChatComponents.problem
          :if={@refused}
          reason={@refused}
          organisation={@organisation}
          settings?={@settings?}
          again={:form}
          allowance={@allowance}
        />
        <.problems list={sentences(@problems)} />
      </div>

      <RubyChatComponents.composer
        form={@form}
        answering?={@answer != nil}
        closed?={@closed?}
        organisation={@organisation}
      />

      <RubyChatComponents.beside
        :if={@conversation && @beside != []}
        conversations={@beside}
        current={@conversation.id}
        organisation={@organisation}
      />
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("draft", %{"message" => %{"text" => text}}, socket) when is_binary(text),
    do: {:noreply, assign_form(socket, text)}

  def handle_event("send", %{"message" => %{"text" => text}}, socket),
    do: {:noreply, say(socket, non_blank(text))}

  # A thing to ask: the button sends its words.
  def handle_event("ask", %{"text" => text}, socket), do: {:noreply, say(socket, non_blank(text))}

  # Stop names the message of the member, so it works before the reply
  # has a row. The page changes when the topic says that the reply stopped.
  # "Try again" sends the message of the member again: one of this
  # conversation, by its id.
  def handle_event("again", %{"id" => id}, %{assigns: %{messages: messages}} = socket)
      when is_binary(id) do
    with %{source: :ruby, response_to_id: ^id, reason: reason} <- List.last(messages),
         true <- RubyWords.again?(reason),
         %{text: text} <- Enum.find(messages, &(&1.id == id)) do
      {:noreply, say(socket, text)}
    else
      _not_the_last_failure -> {:noreply, socket}
    end
  end

  def handle_event(
        "rename",
        %{"name" => %{"title" => title}},
        %{assigns: %{conversation: %{} = conversation}} = socket
      )
      when is_binary(title) do
    case Ruby.rename_conversation(conversation, non_blank(title), scope(socket)) do
      {:ok, conversation} ->
        {:noreply,
         socket
         |> assign(conversation: conversation, page_title: RubyWords.title(conversation))
         |> assign_name_form(conversation)
         |> assign(beside: beside(socket))
         |> put_flash(:info, "The conversation has a new name.")}

      # A problem of the name is in the form. Any other, such as a
      # conversation that another tab removed, is above it, and the page
      # reads again: it leaves a conversation that is gone.
      {:error, error} ->
        {named, other} = Enum.split_with(Ruby.problems(error), &match?({:title, _words}, &1))
        socket = assign_name_form(socket, %{"title" => title}, named)

        {:noreply, if(other == [], do: socket, else: socket |> assign(problems: other) |> read())}
    end
  end

  def handle_event("remove", _params, %{assigns: %{conversation: %{} = conversation}} = socket) do
    case Ruby.remove_conversation(conversation, scope(socket)) do
      :ok ->
        {:noreply,
         socket
         |> leave()
         |> put_flash(:info, "The conversation is removed.")
         |> push_navigate(to: start_path(socket) <> "/conversations")}

      {:error, error} ->
        {:noreply, socket |> assign(problems: Ruby.problems(error)) |> read()}
    end
  end

  def handle_event("stop", _params, %{assigns: %{answer: %{asked: id}}} = socket) do
    with {:ok, %{} = message} <- Ruby.message(id, scope(socket)) do
      Ruby.stop_reply(message, scope(socket))
    end

    {:noreply, socket}
  end

  # "Was this answer right?": a reply of this conversation, read as the
  # person. The page reads again, so the button shows as pressed.
  def handle_event("rate", %{"reply" => id, "rating" => rating}, socket)
      when is_binary(id) and is_map_key(@ratings, rating) do
    with {:ok, reply} <- reply_of(socket, id),
         {:ok, _reply} <- Ruby.rate_reply(reply, Map.fetch!(@ratings, rating), scope(socket)) do
      {:noreply, socket |> rate_problems(id, []) |> read()}
    else
      error -> {:noreply, socket |> rate_problems(id, problems_of(error)) |> read()}
    end
  end

  def handle_event("report", %{"report" => %{"reply" => id} = params}, socket)
      when is_binary(id) do
    values = %{rating_note: non_blank(params["rating_note"]), send: params["send"] == "true"}

    with {:ok, reply} <- reply_of(socket, id),
         {:ok, reply} <- Ruby.report_reply(reply, values, scope(socket)) do
      words =
        if reply.reported_at,
          do: "The answer is sent to the administrators.",
          else: "What was wrong is saved."

      {:noreply, socket |> rate_problems(id, []) |> put_flash(:info, words) |> read()}
    else
      error -> {:noreply, socket |> rate_problems(id, problems_of(error)) |> read()}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  # A reply of the conversation of the page, and of no other one.
  defp reply_of(%{assigns: %{conversation: %{id: conversation_id}}} = socket, id) do
    case Ruby.message(id, scope(socket)) do
      {:ok, %{source: :ruby, conversation_id: ^conversation_id} = reply} -> {:ok, reply}
      _other -> :gone
    end
  end

  defp reply_of(_socket, _id), do: :gone

  # A refusal of "Was this answer right?" shows below that answer, and
  # goes when the next press of it succeeds.
  defp rate_problems(socket, id, []),
    do: assign(socket, rate_problems: Map.delete(socket.assigns.rate_problems, id))

  defp rate_problems(socket, id, problems),
    do:
      assign(socket,
        rate_problems: Map.put(socket.assigns.rate_problems, id, sentences(problems))
      )

  defp problems_of({:error, error}), do: Ruby.problems(error)
  defp problems_of(_gone), do: [{nil, "That answer is not in this conversation any more"}]

  # The reply has a row, or it ended: the page reads the conversation
  # again, and the status says the state once.
  @impl true
  def handle_info({:ruby, :reply, _id, state}, %{assigns: %{conversation: %{}}} = socket) do
    said = if state == :streaming, do: RubyWords.said(:working), else: RubyWords.said(state)
    {:noreply, socket |> read() |> assign(:said, said)}
  end

  # The whole text of the reply so far, for the answer that the page shows:
  # a late message of an earlier reply changes nothing.
  def handle_info({:ruby, :text, id, text}, %{assigns: %{answer: %{} = answer}} = socket)
      when is_binary(text) and text != "" and (is_nil(answer.id) or answer.id == id) do
    said = if answer.blocks == [], do: RubyWords.said(:writing), else: socket.assigns.said
    answer = %{answer | id: id, blocks: blocks(text, socket.assigns)}
    {:noreply, assign(socket, answer: answer, said: said)}
  end

  # A step of the reply: a call of a tool that started or ended, as code
  # made it. The references that it returned are records that a link of
  # Ruby may name.
  def handle_info(
        {:ruby, :step, id, %{"call_id" => call_id} = step},
        %{assigns: %{answer: %{} = answer}} = socket
      )
      when is_nil(answer.id) or answer.id == id do
    steps =
      if Enum.any?(answer.steps, &(&1["call_id"] == call_id)),
        do: Enum.map(answer.steps, &if(&1["call_id"] == call_id, do: step, else: &1)),
        else: answer.steps ++ [step]

    known = for %{"ref" => ref} <- step["refs"] || [], into: socket.assigns.known, do: ref

    {:noreply,
     assign(socket,
       answer: %{answer | id: id, steps: steps},
       known: known,
       said: RubyWords.said_step(step)
     )}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  # Ruby takes one message at a time, and no blank one. The first message
  # makes the conversation, and the page goes to its path, where `open/2`
  # takes up the topic and reads the message.
  defp say(%{assigns: %{answer: nil, conversation: nil}} = socket, text) when is_binary(text) do
    with {:ok, conversation} <-
           Ruby.start_conversation(about_attrs(socket.assigns.about), scope(socket)),
         {:ok, _message} <- said(conversation, text, socket) do
      socket
      |> assign_form("")
      |> push_patch(to: conversation_path(socket, conversation.id))
      |> push_event("ruby:newest", %{})
    else
      {:error, error} -> refused(socket, error, text)
    end
  end

  defp say(%{assigns: %{answer: nil, conversation: %{id: id}}} = socket, text)
       when is_binary(text) do
    case Ruby.say(id, text, scope(socket)) do
      {:ok, message} ->
        socket
        |> assign(messages: socket.assigns.messages ++ [message], answer: new_answer(message.id))
        |> assign(said: RubyWords.said(:working), problems: [], refused: nil)
        |> assign(beside: beside(socket))
        |> assign_form("")
        |> push_event("ruby:newest", %{})

      {:error, error} ->
        refused(socket, error, text)
    end
  end

  defp say(socket, _text), do: socket

  # A message that Ruby refused for a reason, such as the allowance, says
  # so in the place of the answer, with its way on, and its words go back
  # into the field, so that "Try again" sends them. Any other error is a
  # problem of the form.
  defp refused(socket, error, text) do
    case Ruby.refusal(error) do
      nil ->
        assign(socket, problems: Ruby.problems(error), refused: nil)

      reason ->
        socket
        |> assign(problems: [], refused: reason, allowance: allowance(socket, reason))
        |> assign_form(text)
    end
  end

  # The allowance of the month, for the words of a message past it.
  defp allowance(socket, :allowance), do: Ruby.settings(socket.assigns.organisation).allowance
  defp allowance(_socket, _reason), do: nil

  # A first message that Ruby refused, past the allowance for one, leaves
  # no empty conversation behind.
  defp said(conversation, text, socket) do
    case Ruby.say(conversation.id, text, scope(socket)) do
      {:ok, message} ->
        {:ok, message}

      {:error, error} ->
        Ruby.remove_conversation(conversation, scope(socket))
        {:error, error}
    end
  end

  # First the topic, then the messages: a change between the two is in the
  # messages, and one after them is on the topic.
  defp open(socket, conversation) do
    socket = leave(socket)
    if connected?(socket), do: Ruby.subscribe(conversation.id, scope(socket))

    socket =
      socket
      |> assign(conversation: conversation, problems: [], refused: nil)
      |> assign(:about, about(conversation.about, socket))
      |> assign_name_form(conversation)
      |> read()

    # A page that opens while Ruby answers says so once.
    said =
      case socket.assigns.answer do
        nil -> nil
        %{blocks: []} -> RubyWords.said(:working)
        _writing -> RubyWords.said(:writing)
      end

    assign(socket, :said, said)
  end

  # The conversation as the database has it: its title, which Ruby gives
  # after the first answer, and its messages. A reply that is still
  # written is the answer below the list, with its words so far.
  defp read(%{assigns: %{conversation: %{id: id}}} = socket) do
    with {:ok, %{} = conversation} <- Ruby.conversation(id, scope(socket)),
         {:ok, messages} <- Ruby.messages(id, scope(socket)) do
      known = Ruby.refs(messages)

      {messages, answer} =
        split(messages, %{organisation: socket.assigns.organisation, known: known})

      assign(socket,
        known: known,
        conversation: conversation,
        page_title: RubyWords.title(conversation),
        messages: messages,
        answer: answer,
        closed?: Enum.any?(messages, &(&1.reason == :refused)),
        beside: beside(socket)
      )
      |> forget_refusal()
    else
      _gone -> push_navigate(socket, to: start_path(socket))
    end
  end

  # A refusal of the form is out of date once the conversation is closed:
  # the form is gone.
  defp forget_refusal(%{assigns: %{closed?: true}} = socket),
    do: assign(socket, refused: nil, problems: [])

  defp forget_refusal(socket), do: socket

  defp split(messages, assigns) do
    case List.last(messages) do
      %{source: :ruby, state: :streaming} = reply ->
        answer = %{new_answer(reply.response_to_id) | id: reply.id, steps: reply.steps || []}
        {Enum.drop(messages, -1), %{answer | blocks: blocks(reply.text, assigns)}}

      # The job has not made the reply yet.
      %{source: :user} = message ->
        {messages, new_answer(message.id)}

      _whole_reply_or_nothing ->
        {messages, nil}
    end
  end

  # A page that moves to another conversation, or to the start, leaves the
  # topic of the one before.
  defp leave(%{assigns: %{conversation: %{id: id}}} = socket) do
    if connected?(socket) do
      Ruby.unsubscribe(id)
      forget()
    end

    socket
  end

  defp leave(socket), do: socket

  # A message of the topic that the page left, which was on its way: the
  # page of the next conversation must not take its words or its records.
  # No message of the next topic is here yet, since the page listens to it
  # only after this.
  defp forget do
    receive do
      {:ruby, _kind, _reply_id, _value} -> forget()
    after
      0 -> :ok
    end
  end

  # The record that a page opened Ruby from (`?about=resident:<id>`), or
  # that a conversation is about, when the person can still read it. A
  # reference that names no record of theirs is no record: the page opens
  # as a plain start.
  defp about(ref, socket) do
    case Ruby.about(ref, scope(socket)) do
      {:ok, about} -> about
      :error -> nil
    end
  end

  defp about_attrs(nil), do: %{}
  defp about_attrs(%{ref: ref}), do: %{about: ref}

  # The things to ask that the start shows: about the record, when there
  # is one, and else about the organisation. Each needs a tool that the
  # role of the person can read.
  defp asks(user, organisation, about) do
    all = if about, do: RubyWords.asks_about(about), else: RubyWords.asks()

    all
    |> Enum.filter(fn {tool, _words} -> Ruby.reads?(user, organisation, tool) end)
    |> Enum.map(fn {_tool, words} -> words end)
    |> Enum.take(@asks)
  end

  defp recent(socket), do: last_conversations(socket, @recent)
  defp beside(socket), do: last_conversations(socket, @beside)

  # The newest conversations of the person, and no more: a page of them.
  defp last_conversations(socket, count) do
    case Ruby.conversations(scope(socket) ++ [page: [limit: count]]) do
      {:ok, %{results: conversations}} -> conversations
      _none -> []
    end
  end

  # `asked` is the message of the member that the answer is for: Stop
  # names it.
  defp new_answer(asked), do: %{id: nil, asked: asked, steps: [], blocks: []}

  # The words of Ruby, with a link only to a record of this conversation.
  defp blocks(text, %{organisation: organisation, known: known}),
    do: RubyMarkdown.blocks(text, organisation: organisation, known: known)

  defp assign_form(socket, text),
    do: assign(socket, :form, to_form(%{"text" => text}, as: :message))

  # The form of a new name, with the name that the conversation has, or
  # with what the person typed and the problems of it.
  defp assign_name_form(socket, %{title: title}),
    do: assign_name_form(socket, %{"title" => title || ""}, [])

  defp assign_name_form(socket, params, problems) do
    errors = for {field, words} <- problems, field == :title, do: {:title, {words, []}}
    assign(socket, :name_form, to_form(params, as: :name, errors: errors, action: :validate))
  end

  # The words of each problem as a sentence above the form: a problem of
  # a field, such as the text of a message, names what to do.
  defp sentences(problems) do
    for {_field, words} <- problems do
      {first, rest} = String.split_at(words, 1)
      String.upcase(first) <> rest
    end
  end

  defp scope(socket),
    do: [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

  defp start_path(socket), do: ~p"/o/#{socket.assigns.organisation.short_name}/ruby"

  defp conversation_path(socket, id),
    do: ~p"/o/#{socket.assigns.organisation.short_name}/ruby/#{id}"
end
