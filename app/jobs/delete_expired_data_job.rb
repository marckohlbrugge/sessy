class DeleteExpiredDataJob < ApplicationJob
  queue_as :default

  # Deleting a source locks the same messages and events in another order.
  retry_on ActiveRecord::Deadlocked

  def perform
    Source.with_retention_policy.find_each do |source|
      source.delete_expired_data
    end

    Webhook.delete_orphaned
  end
end
