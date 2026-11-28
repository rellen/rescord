defmodule RescordWeb.RubyHowLive do
  @moduledoc """
  "How Ruby works" (ADR 0069), at `/o/<short name>/ruby/how-it-works`: a
  page of plain words for a member, which the start of Ruby links to. It
  says what Ruby does, where a question goes, what Rescord keeps, and how
  Ruby is turned off.

  Where a question goes is the sentence that the administrator agreed to
  when they turned Ruby on, as the settings keep it: the page shows no
  provider and no model. Like the page of Ruby, it is there only for a
  person whom `Rescord.Ruby.available?/2` lets ask Ruby.

  The words hold for a Ruby that only reads. A version in which Ruby
  prepares records changes this page.
  """

  use RescordWeb, :live_view

  alias Rescord.Ruby
  alias RescordWeb.RubyWords

  @impl true
  def mount(_params, _session, socket) do
    unless socket.assigns.ruby?, do: raise(RescordWeb.NotFound)

    settings = Ruby.settings(socket.assigns.organisation)

    {:ok,
     assign(socket,
       page_title: "How Ruby works",
       place: settings.agreed_words,
       days: settings.retention_days
     )}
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
    >
      <.header icon={Icons.section(:ruby)}>
        <:crumb navigate={~p"/o/#{@organisation.short_name}/ruby"}>Ruby</:crumb>
        How Ruby works
        <:subtitle>
          What Ruby does, where your questions go, and what Rescord keeps.
        </:subtitle>
      </.header>

      <section aria-labelledby="does-heading">
        <h2 id="does-heading">What Ruby does</h2>
        <p>
          Ruby answers questions about the residents, the tasks and the supplies of {@organisation.name}.
          It reads the records that you can read, as you, and no other. It changes no record.
        </p>
        <p>
          Ruby is a computer program, and it can be wrong. It links the records that it names,
          and "From the records" under an answer has a card for each of them: check an answer
          there before you act on it. Ruby gives no veterinary advice.
        </p>
      </section>

      <section aria-labelledby="goes-heading">
        <h2 id="goes-heading">Where your questions go</h2>
        <p :if={@place}>
          A language model writes the answers of Ruby. The administrators of {@organisation.name} chose where it runs: {@place}.
        </p>
        <p>
          To answer, Rescord sends the model what you typed, the earlier messages of the
          conversation, and the records that Ruby reads for it. A journal note goes as it is, also
          when it names a person. The model also gets the name of {@organisation.name}, the name of
          your role, the day and the time zone.
        </p>
        <p>
          The model does not get your name, your email address, the list of the members, a photo
          or a file.
        </p>
      </section>

      <section aria-labelledby="kept-heading">
        <h2 id="kept-heading">What Rescord keeps</h2>
        <p>
          Rescord keeps a conversation for {RubyWords.days(@days)} after its last message, and
          then deletes it. While you can ask Ruby, you can remove a conversation, or all of yours.
          When you leave {@organisation.name}, Rescord deletes your conversations.
        </p>
        <p>
          The administrators of {@organisation.name}, whose role can change its settings, can read
          what you ask Ruby. No other member can. When you send an answer that was not right to
          the administrators, they read that question, its answer and what Ruby read for it.
        </p>
        <p>
          Rescord counts how much each member uses Ruby, for the allowance of the month: the
          replies and their cost, with no word of a conversation.
        </p>
      </section>

      <section aria-labelledby="off-heading">
        <h2 id="off-heading">How Ruby is turned off</h2>
        <p>
          Nobody has to use Ruby. An administrator turns it off for {@organisation.name} in the
          settings of Ruby, or takes the power to ask Ruby from a role. Then nothing more goes to
          the model. The conversations stay until their days are over, and a member who cannot
          ask Ruby cannot open them.
        </p>
      </section>
    </Layouts.app>
    """
  end
end
