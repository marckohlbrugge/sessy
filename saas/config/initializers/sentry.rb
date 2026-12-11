# Hosted edition only: the OSS Gemfile doesn't include Sentry, and without
# SENTRY_DSN (set in config/deploy.saas.yml) nothing is sent anywhere.
Sentry.init do |config|
  config.dsn = ENV["SENTRY_DSN"]
  config.enabled_environments = %w[ production ]
  config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]
  config.send_default_pii = true
  config.rails.register_error_subscriber = true

  # Errors only; no performance tracing.
  config.traces_sample_rate = 0.0

  # Process-lifecycle exceptions fired on Kamal deploys and worker shutdown, not application bugs.
  config.excluded_exceptions += %w[
    Interrupt
    SignalException
    SystemExit
  ]

  # A `bin/rails runner` script that crashes (`kamal runner` one-offs) has
  # already shown its error to whoever ran it.
  config.before_send = lambda do |event, _hint|
    event unless event.tags[:source].in?(%w[ runner application.runner.railties ])
  end
end
