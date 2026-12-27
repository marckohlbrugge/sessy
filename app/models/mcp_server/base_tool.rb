class McpServer::BaseTool < MCP::Tool
  # Raised by tools for expected, caller-facing failures (unknown filter
  # values, missing records). Anything else renders as a generic internal
  # error: raw exception text never reaches programmatic callers.
  class ToolError < StandardError; end

  # Shared by search_events / email_stats so scanners see one shape for the
  # date window the tool actually applied.
  APPLIED_DATE_RANGE_SCHEMA = {
    type: "object",
    properties: {
      preset: { type: "string" },
      from: { type: [ "string", "null" ] },
      to: { type: [ "string", "null" ] }
    },
    required: [ "preset", "from", "to" ],
    additionalProperties: false
  }.freeze

  # One shape for a source wherever a tool returns one, plus the details an
  # agent needs to wire AWS SES up to it. The webhook URL embeds the source
  # token, which is ingestion-only: it lets a holder post events, not read them.
  SOURCE_SCHEMA = {
    type: "object",
    properties: {
      id: { type: "integer" },
      name: { type: "string" },
      color: { type: "string", enum: Source::Colors::ALL },
      retention_days: { type: [ "integer", "null" ], description: "Per-source retention override; null means the account default applies (see effective_retention_days)" },
      effective_retention_days: { type: [ "integer", "null" ], description: "Days of history kept after the account default is applied; null means forever" },
      url: { type: "string", description: "Web UI page for the source" }
    },
    required: %w[id name color retention_days effective_retention_days url],
    additionalProperties: false
  }.freeze

  SETUP_SCHEMA = {
    type: "object",
    properties: {
      webhook_url: { type: "string", description: "HTTPS endpoint for the SNS subscription" },
      config_set_name: { type: "string", description: "Suggested SES configuration set name" },
      sns_topic_name: { type: "string", description: "Suggested SNS topic name" },
      aws_region: { type: [ "string", "null" ], description: "SES region, chosen on the Setup page or inferred from the confirmed SNS topic; null until then" },
      launch_stack_url: { type: "string", description: "CloudFormation quick-create link that provisions everything in the user's AWS account; opens the console's last-used region until aws_region is set" },
      setup_url: { type: "string", description: "Step-by-step setup guide in the web UI" },
      steps: { type: "array", items: { type: "string" }, description: "The AWS-side steps that remain, in order" }
    },
    required: %w[webhook_url config_set_name sns_topic_name aws_region launch_stack_url setup_url steps],
    additionalProperties: false
  }.freeze

  class << self
    # Tools default to the read-only hints; the few write tools override
    # `annotations` in their own class body so tools/list stays honest.
    def inherited(subclass)
      super
      subclass.annotations(read_only_hint: true, idempotent_hint: true, destructive_hint: false, open_world_hint: false)
    end

    def call(server_context:, **args)
      json_response perform(**args, account: server_context[:account], app_base_url: server_context[:app_base_url])
    rescue ToolError => error
      error_response error.message
    rescue StandardError => error
      Rails.error.report(error)
      error_response "Internal error. It has been logged — try again, or adjust the arguments."
    end

    private

    # structured_content is the spec's machine-readable channel; the text
    # block mirrors it for clients that only read content.
    def json_response(payload)
      MCP::Tool::Response.new([ { type: "text", text: JSON.pretty_generate(payload) } ], structured_content: payload)
    end

    def error_response(message)
      MCP::Tool::Response.new([ { type: "text", text: message } ], error: true)
    end

    # Tenancy chokepoint: every query starts from the account's sources and
    # scopes by the denormalized source_id FK — ingestion always sets it, and
    # the 20260418120000 migration backfilled the historical NULLs, so the FK
    # is authoritative and keeps the composite events indexes in play. Only
    # events of a deleted source have none, and those should not show up.
    def account_events(account)
      Event.where(source_id: account.sources.select(:id))
    end

    def account_messages(account)
      Message.where(source_id: account.sources.select(:id))
    end

    def find_source!(account, source_id)
      account.sources.find_by(id: source_id) ||
        raise(ToolError, "Unknown source_id: #{source_id.to_i}. Use list_sources for this account's sources.")
    end

    def source_payload(source, app_base_url)
      {
        id: source.id,
        name: source.name,
        color: source.color,
        retention_days: source.retention_days,
        effective_retention_days: source.effective_retention_days,
        url: "#{app_base_url}#{routes.source_path(source)}"
      }
    end

    def setup_payload(source, app_base_url)
      webhook_url = "#{app_base_url}#{routes.webhook_path(source_token: source.token)}"
      setup_url = "#{app_base_url}#{routes.source_setup_path(source)}"

      {
        webhook_url: webhook_url,
        config_set_name: source.config_set_name,
        sns_topic_name: source.sns_topic_name,
        aws_region: source.aws_region,
        launch_stack_url: source.launch_stack_url(webhook_url: webhook_url),
        setup_url: setup_url,
        steps: [
          "Fastest: open launch_stack_url (or click Launch Stack at #{setup_url}) to create everything below in one CloudFormation stack (no IAM resources); the console opens in its last-used region, so check the region on the review page or set it at #{setup_url} first; or follow the manual steps",
          "Create an SES configuration set named #{source.config_set_name}",
          "Create a standard SNS topic named #{source.sns_topic_name}",
          "Subscribe the topic to the webhook_url over HTTPS with raw message delivery disabled; confirmation is automatic",
          "Add an SNS event destination to the configuration set for all event types (send, delivery, bounce, complaint, deliveryDelay, open, click, reject, renderingFailure, subscription)",
          "Send mail with the configuration set (X-SES-CONFIGURATION-SET header or configuration_set_name), then check search_events"
        ]
      }
    end

    def routes
      Rails.application.routes.url_helpers
    end

    def resolve_date_params(date_range: nil, from_date: nil, to_date: nil)
      if date_range == "custom"
        from_date = resolve_custom_date(:from_date, from_date)
        to_date = resolve_custom_date(:to_date, to_date, end_of_day: true)
      end

      { date_range: date_range, from_date: from_date, to_date: to_date }
    end

    # Agents naturally pass bare dates, and a date-only bound parses to
    # midnight — which would silently exclude the end day's own events.
    # Normalize date-only bounds to span the whole day; timestamped bounds
    # pass through untouched.
    def resolve_custom_date(key, value, end_of_day: false)
      return if value.blank?

      Time.iso8601(value)
      value
    rescue ArgumentError
      begin
        date = Date.parse(value)
        (end_of_day ? date.end_of_day : date.beginning_of_day).iso8601
      rescue ArgumentError
        raise ToolError, "Invalid #{key}: #{value}. Use an ISO 8601 date or timestamp."
      end
    end

    # What the caller should report back: the window actually applied, so an
    # invisible default never turns "outside the window" into "never sent".
    def applied_date_range(params)
      from, to = Event.date_range_from_params(params)
      {
        preset: params[:date_range].presence || "last_30_days",
        from: from&.iso8601,
        to: to&.iso8601
      }
    end

    def empty_result_hint(params)
      preset = params[:date_range].presence || "last_30_days"
      return if preset == "all_time"

      "No events in the applied #{preset.humanize.downcase} window. Older data may exist — retry with date_range \"all_time\" or a custom range."
    end

    # Diagnostic payloads quote remote SMTP servers; cap string length so an
    # attacker-authored diagnostic can't balloon the response.
    def truncate_strings(value, limit: 500)
      case value
      when String then value.truncate(limit)
      when Hash then value.transform_values { |nested| truncate_strings(nested, limit: limit) }
      when Array then value.map { |nested| truncate_strings(nested, limit: limit) }
      else value
      end
    end
  end
end
