defmodule RescordWeb.RubyReadLive do
  @moduledoc """
  An administrator reads the conversations of one member with Ruby
  (ADR 0069, decision D9 of the design): at
  `/o/<short name>/settings/ruby/members/<user id>` their list, and at
  `.../<user id>/<conversation id>` one of them, as the page of the member
  draws it, with the same function components.

  It reads and changes nothing: it has no event, it hears no change, and
  it draws no form and no button but those of the collection. An answer
  on its way is one line, and the page is read once when it opens. A
  LiveView of its own, and no mode of `RescordWeb.RubyLive`, so that no
  fault puts the form of a message in front of an administrator.

  Only a member whose role has the power `settings` opens it
  (`Rescord.Ruby.reads_conversations?/1`), and only for a person who is a
  member now: for anybody else the address is a page that is not there.
  The way in is the table of the use on the settings of Ruby.
  """

  use RescordWeb, :live_view
  use Cinder.UrlSync

  alias Rescord.{Accounts, Ruby}
  alias RescordWeb.{NotFound, RubyChatComponents, RubyWords}

  @impl true
  def mount(%{"user_id" => user_id}, _session, socket) do
    with true <- Ruby.reads_conversations?(options(socket)),
         {:ok, user_id} <- Ecto.UUID.cast(user_id),
         %{state: :member, label: name} <- Map.get(Accounts.people(options(socket)), user_id) do
      {:ok,
       assign(socket,
         user_id: user_id,
         name: name,
         days: Ruby.settings(socket.assigns.organisation).retention_days
       )}
    else
      _no -> raise NotFound
    end
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{live_action: :member}} = socket),
    do: {:noreply, assign(socket, page_title: "The conversations of #{socket.assigns.name}")}

  def handle_params(%{"conversation_id" => id}, _uri, socket) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, %{} = conversation} <-
           Ruby.conversation_of(id, socket.assigns.user_id, options(socket)),
         {:ok, messages} <- Ruby.messages(id, options(socket)) do
      {messages, answering?} = whole(messages)

      {:noreply,
       assign(socket,
         page_title: RubyWords.title(conversation),
         conversation: conversation,
         messages: messages,
         answering?: answering?,
         known: Ruby.refs(messages)
       )}
    else
      _no -> raise NotFound
    end
  end

  # The whole messages, and whether an answer is on its way: a reply that
  # Ruby still writes, or a message of the member that has none yet.
  defp whole(messages) do
    case List.last(messages) do
      %{source: :ruby, state: :streaming} -> {Enum.drop(messages, -1), true}
      %{source: :user} -> {messages, true}
      _whole_or_nothing -> {messages, false}
    end
  end

  # The page offers no event and hears nothing. Anything that comes is
  # ignored, and changes nothing.
  @impl true
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}

  defp options(socket),
    do: [actor: socket.assigns.current_user, tenant: socket.assigns.organisation]

  defp member_path(organisation, user_id),
    do: ~p"/o/#{organisation.short_name}/settings/ruby/members/#{user_id}"

  @impl true
  def render(%{live_action: :member} = assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:settings}
    >
      <.header icon={Icons.section(:ruby)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/settings"}>Settings</:crumb>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/settings/ruby"}>Ruby</:crumb>
        The conversations of {@name}
        <:subtitle>
          You read them as an administrator. You cannot add to them, change them or remove them.
        </:subtitle>
      </.header>

      <p>
        Ruby tells each member that the administrators of {@organisation.name} can read what they
        ask it. Rescord removes a conversation {RubyWords.days(@days)} after its last message,
        and the member can remove one sooner.
      </p>

      <section id="conversations" aria-label="Their conversations">
        <Cinder.collection
          id="ruby-read-conversations"
          layout={:list}
          query={
            Ruby.query_to_conversations_of(@user_id,
              actor: @current_user,
              tenant: @organisation,
              query: [load: [:message_count]]
            )
          }
          actor={@current_user}
          tenant={@organisation}
          url_state={@url_state}
          page_size={[default: 25, options: [25, 50, 100]]}
          show_sort={false}
          search={[label: "Find a conversation", placeholder: "A word of its name"]}
        >
          <:controls :let={controls}><.filter_block controls={controls} /></:controls>
          <:col field="title" search />
          <:empty :let={found}>
            <p :if={found.filtered?}>No conversation of {@name} has that in its name.</p>
            <p :if={not found.filtered?}>{@name} has no conversation with Ruby now.</p>
          </:empty>
          <:item :let={conversation}>
            <.link
              navigate={member_path(@organisation, @user_id) <> "/" <> conversation.id}
              id={"conversation-#{conversation.id}"}
            >
              <span>
                {RubyWords.title(conversation)}
                <small>{RubyWords.conversation_line(conversation, nil, @organisation)}</small>
              </span>
            </.link>
          </:item>
        </Cinder.collection>
      </section>
    </Layouts.app>
    """
  end

  def render(%{live_action: :conversation} = assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      organisation={@organisation}
      inbox={@inbox}
      ruby={@ruby?}
      section={:settings}
      data-layout="chat"
    >
      <.header icon={Icons.section(:ruby)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/settings"}>Settings</:crumb>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/settings/ruby"}>Ruby</:crumb>
        <:crumb navigate={member_path(@organisation, @user_id)}>{@name}</:crumb>
        {RubyWords.title(@conversation)}
        <:subtitle>
          A conversation of {@name} with Ruby. You read it as an administrator. You cannot add to
          it or change it.
        </:subtitle>
      </.header>

      <section aria-label="Conversation">
        <ol id="ruby-messages">
          <li :for={message <- @messages} :key={message.id} id={"message-#{message.id}"}>
            <RubyChatComponents.message
              message={message}
              organisation={@organisation}
              known={@known}
              reader={@name}
            />
          </li>
        </ol>
        <p :if={@answering?} id="ruby-answering">{RubyWords.answering(@name)}</p>
        <p>
          <small>
            Rescord removes this conversation {RubyWords.days(@days)} after its last message,
            and {@name} can remove it sooner.
          </small>
        </p>
      </section>
    </Layouts.app>
    """
  end
end
