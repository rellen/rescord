defmodule RescordWeb.FaultComponents do
  @moduledoc """
  The parts of the page of the faults, `/root/faults` (ADR 0125): the
  reporters that are on, the DSN of the sender in the format of Sentry and
  its test, the list of the faults, and one fault with its samples and the
  event that the sender writes for it.

  No part gets the DSN, and none can show one: the page has its hint, the
  host and the project.
  """

  use RescordWeb, :html

  alias Rescord.Faults
  alias RescordWeb.FaultWords

  @doc "Where the faults go: a box for each reporter, the days, and the alerts."
  attr :form, Phoenix.HTML.Form, required: true
  attr :settings, :map, required: true
  attr :reporters, :list, required: true, doc: "the modules of the reporters"
  attr :problems, :list, default: []

  def settings_form(assigns) do
    ~H"""
    <section aria-labelledby="faults-settings-heading">
      <h2 id="faults-settings-heading">Where the faults go</h2>
      <p>
        A fault is a warning or an error of the server, or a process that crashed. Each reporter
        that is on gets the same fault: where in the code, what kind of error, its safe reason,
        the frames of its stack with no value of a variable, and the route template of its page,
        such as <code>/o/:organisation/residents/:id</code>. A fault never holds what a person typed,
        a name, an address, or the path of a request.
      </p>
      <.form for={@form} id="faults-settings" phx-change={Drafts.event(:form)} phx-submit="save">
        <fieldset id="faults-reporters">
          <legend>Reporters</legend>
          <input type="hidden" name={@form[:reporters].name <> "[]"} value="" />
          <%= for reporter <- @reporters do %>
            <label>
              <input
                type="checkbox"
                name={@form[:reporters].name <> "[]"}
                value={reporter.key()}
                checked={to_string(reporter.key()) in @form[:reporters].value}
                aria-describedby={"faults-reporter-#{reporter.key()}"}
              />
              {reporter.name()}
            </label>
            <small id={"faults-reporter-#{reporter.key()}"}>
              {reporter.description()}
              <span :if={not reporter.ready?(@settings)}>It needs a DSN below first.</span>
            </small>
          <% end %>
        </fieldset>

        <.input
          id={@form[:keep_days].id}
          name={@form[:keep_days].name}
          type="number"
          label="Days to keep a fault that does not come back"
          value={@form[:keep_days].value}
          errors={problems_of(@problems, :keep_days)}
          min="1"
          max="365"
          required
        />

        <input type="hidden" name={@form[:alert].name} value="false" />
        <label>
          <input
            type="checkbox"
            name={@form[:alert].name}
            value="true"
            checked={@form[:alert].value == "true"}
            aria-describedby="faults-alert-hint"
          /> Alert the root users who watch the server of a new fault
        </label>
        <small id="faults-alert-hint">
          A new fault, or a resolved one that comes back, sends an alert to each root user who asked
          for the alerts on the page <.link navigate={~p"/root/health"}>Sanity checks</.link>: a
          message with a link to this page, and nothing of the fault. At most one an hour.
        </small>

        <.problems list={for {nil, words} <- @problems, do: words} />

        <footer>
          <.button type="submit" variant="primary">Save the settings</.button>
        </footer>
      </.form>
    </section>
    """
  end

  @doc "The DSN of the sender in the format of Sentry, and its test."
  attr :settings, :map, required: true
  attr :problems, :list, default: []
  attr :testing?, :boolean, default: false

  def sender(assigns) do
    {kind, words} = FaultWords.result(assigns.settings.test_result, assigns.settings.test_status)

    {last_kind, last_words} =
      FaultWords.result(assigns.settings.last_result, assigns.settings.last_status)

    assigns =
      assign(assigns, kind: kind, words: words, last_kind: last_kind, last_words: last_words)

    ~H"""
    <section aria-labelledby="faults-sender-heading">
      <h2 id="faults-sender-heading">The sender in the format of Sentry</h2>
      <p>
        It sends each fault as an envelope of Sentry to one DSN: a Sentry of your own, GlitchTip,
        sentry.io or another receiver. A hosted receiver keeps the faults in its own country, which
        may not be yours. It sends the fields of the fault and nothing more: no request, no header,
        no path, no query string, no address and no user.
      </p>
      <dl id="faults-sender-status">
        <div>
          <dt>DSN</dt>
          <dd>{@settings.dsn_hint || "None"}</dd>
        </div>
        <div>
          <dt>Last send</dt>
          <dd>
            <.state kind={@last_kind}>{@last_words}</.state>
            <span :if={@settings.last_sent_at}>{FaultWords.time(@settings.last_sent_at)}</span>
          </dd>
        </div>
      </dl>
      <form id="faults-dsn-form" phx-submit="save_dsn">
        <.input
          id="faults_dsn"
          name="faults[sentry_dsn]"
          type="password"
          label="A new DSN"
          value=""
          errors={problems_of(@problems, :sentry_dsn)}
          hint="Such as https://key@receiver.example.org/1. Only to an address with https://, or to this machine. Rescord keeps it encrypted, and no page shows it again."
          autocomplete="off"
        />
        <footer>
          <.button type="submit">Save the DSN</.button>
        </footer>
        <.confirm :if={@settings.dsn_hint} id="faults-delete-dsn" summary="Delete the DSN">
          <p>The sender then sends nothing.</p>
          <.button type="button" variant="danger" phx-click="forget_dsn">Delete the DSN</.button>
        </.confirm>
      </form>

      <h3>Send a test</h3>
      <p :if={@settings.tested_at} id="faults-test-result" role="status">
        <.state kind={@kind}>{@words}</.state>
        {FaultWords.time(@settings.tested_at)}
      </p>
      <p :if={!@settings.tested_at} id="faults-test-result">Nobody sent a test yet.</p>
      <p>
        <.button id="faults-test" phx-click="test" disabled={@testing? or is_nil(@settings.dsn_hint)}>
          <.icon name="arrow-path" spin={@testing?} />
          {if @testing?, do: "Sending", else: "Send a test"}
        </.button>
      </p>
      <p><small>A test sends a warning named "A test of the faults" to the saved DSN.</small></p>
    </section>
    """
  end

  @doc "The faults in the store, the last first."
  attr :current_user, :map, required: true
  attr :url_state, :any, required: true
  attr :count, :map, required: true

  def faults(assigns) do
    ~H"""
    <section aria-labelledby="faults-list-heading">
      <h2 id="faults-list-heading">Faults</h2>
      <p id="faults-summary">In the store: {FaultWords.summary(@count)}.</p>
      <Cinder.collection
        id="faults"
        query={Faults.query_to_fault_list(%{}, actor: @current_user)}
        actor={@current_user}
        url_state={@url_state}
      >
        <:controls :let={controls}><.filter_block controls={controls} /></:controls>
        <:empty :let={found}>
          <p :if={found.filtered?}>No fault matches the filter.</p>
          <p :if={not found.filtered?}>The store has no fault.</p>
        </:empty>
        <:col
          :let={fault}
          field="state"
          label="State"
          filter={[type: :select, prompt: "Any state", options: state_options()]}
        >
          <.fault_state state={fault.state} />
        </:col>
        <:col
          :let={fault}
          field="level"
          label="Level"
          filter={[
            type: :select,
            prompt: "Any level",
            options: [{"Error", :error}, {"Warning", :warning}]
          ]}
        >
          <.fault_level level={fault.level} />
        </:col>
        <:col :let={fault} field="words" label="Fault">
          <.link navigate={~p"/root/faults/#{fault.id}"}>{fault.words}</.link>
          <small data-label="Kind"><code>{fault.kind}</code></small>
        </:col>
        <:col :let={fault} field="route" label="Route">
          <code :if={fault.route} data-label="Route">{fault.route}</code>
        </:col>
        <:col :let={fault} field="count" label="Times" sort>
          <span data-label="Times">{RescordWeb.Locale.number(fault.count)}</span>
        </:col>
        <:col :let={fault} field="last_at" label="Last" sort>
          <span data-label="Last">{FaultWords.time(fault.last_at)}</span>
        </:col>
      </Cinder.collection>
      <.confirm id="faults-forget-all" summary="Delete each fault" final>
        <p>The store keeps no fault, and no sample. A fault that comes again is new.</p>
        <.button type="button" variant="danger" phx-click="forget_all">Delete each fault</.button>
      </.confirm>
    </section>
    """
  end

  defp state_options, do: [{"Open", :open}, {"Resolved", :resolved}, {"Muted", :muted}]

  @doc "One fault: what it is, its frames, its samples, and what the sender sends of it."
  attr :fault, :map, required: true

  def fault(assigns) do
    assigns = assign(assigns, preview: Faults.preview(assigns.fault))

    ~H"""
    <article id="fault" aria-labelledby="fault-heading">
      <h2 id="fault-heading">{@fault.words}</h2>
      <dl>
        <div>
          <dt>State</dt>
          <dd><.fault_state state={@fault.state} /></dd>
        </div>
        <div>
          <dt>Level</dt>
          <dd><.fault_level level={@fault.level} /></dd>
        </div>
        <div>
          <dt>Kind</dt>
          <dd><code>{@fault.kind}</code></dd>
        </div>
        <div>
          <dt>Reason</dt>
          <dd><code>{@fault.reason}</code></dd>
        </div>
        <div>
          <dt>Place in the code</dt>
          <dd><code>{@fault.site}</code></dd>
        </div>
        <div>
          <dt>Source</dt>
          <dd>{FaultWords.source(@fault.source)}</dd>
        </div>
        <div>
          <dt>Route</dt>
          <dd><code :if={@fault.route}>{@fault.route}</code><span :if={!@fault.route}>None</span></dd>
        </div>
        <div>
          <dt>Times</dt>
          <dd>{RescordWeb.Locale.number(@fault.count)}</dd>
        </div>
        <div>
          <dt>First</dt>
          <dd>{FaultWords.time(@fault.first_at)}</dd>
        </div>
        <div>
          <dt>Last</dt>
          <dd>{FaultWords.time(@fault.last_at)}</dd>
        </div>
        <div :if={@fault.last_request_id}>
          <dt>Request of the last time</dt>
          <dd><code>{@fault.last_request_id}</code></dd>
        </div>
        <div :if={@fault.last_organisation_id}>
          <dt>Organisation of the last time</dt>
          <dd><code>{@fault.last_organisation_id}</code></dd>
        </div>
      </dl>

      <p id="fault-actions">
        <.button :if={@fault.state != :resolved} phx-click="resolve" phx-value-id={@fault.id}>
          <.icon name="check" /> Resolve
        </.button>
        <.button :if={@fault.state != :muted} phx-click="mute" phx-value-id={@fault.id}>
          <.icon name="no-symbol" /> Mute
        </.button>
        <.button :if={@fault.state != :open} phx-click="reopen" phx-value-id={@fault.id}>
          <.icon name="arrow-uturn-left" /> Open again
        </.button>
      </p>
      <p>
        <small>
          A resolved fault that comes back is open again, and alerts. A muted fault still counts,
          and alerts nobody.
        </small>
      </p>

      <h3>The stack</h3>
      <ol :if={@fault.frames != []} id="fault-frames">
        <li :for={frame <- @fault.frames}>
          <code>{frame["module"]}.{frame["function"]}</code>
          <small :if={frame["file"]}>{frame["file"]}:{frame["line"]}</small>
        </li>
      </ol>
      <p :if={@fault.frames == []}>The fault has no stack.</p>

      <h3>The last times</h3>
      <table id="fault-samples">
        <thead>
          <tr>
            <th scope="col">When</th>
            <th scope="col">Words</th>
            <th scope="col">Route</th>
            <th scope="col">Request</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={sample <- @fault.samples}>
            <td>{FaultWords.time(sample.at)}</td>
            <td>{sample.words}</td>
            <td><code :if={sample.route}>{sample.route}</code></td>
            <td><code :if={sample.request_id}>{sample.request_id}</code></td>
          </tr>
        </tbody>
      </table>

      <h3>What the sender sends of it</h3>
      <p>
        The event of the sender in the format of Sentry, as it writes it for the last time of this
        fault, but for its random id:
      </p>
      <pre id="fault-event"><code>{@preview}</code></pre>
    </article>
    """
  end

  attr :state, :atom, required: true

  defp fault_state(assigns) do
    {kind, words} = FaultWords.state(assigns.state)
    assigns = assign(assigns, kind: kind, words: words)

    ~H"""
    <.state kind={@kind} data-label="State">{@words}</.state>
    """
  end

  attr :level, :atom, required: true

  defp fault_level(assigns) do
    {kind, words} = FaultWords.level(assigns.level)
    assigns = assign(assigns, kind: kind, words: words)

    ~H"""
    <.state kind={@kind} data-label="Level">{@words}</.state>
    """
  end

  defp problems_of(problems, field), do: for({^field, words} <- problems, do: words)
end
