module Source::RetentionPolicy
  extend ActiveSupport::Concern

  DELETE_BATCH_SIZE = 1_000

  included do
    validates :retention_days, numericality: { only_integer: true, greater_than: 0, allow_nil: true }

    # Reaches sources with a per-source override AND sources relying on their
    # account's default. The old per-source-only scope silently skipped the
    # account-default case, so the daily job never enforced it.
    scope :with_retention_policy, -> {
      left_joins(:account)
        .where("sources.retention_days IS NOT NULL OR accounts.retention_days IS NOT NULL")
    }
  end

  # Per source first, then the owning account. nil means keep forever.
  def effective_retention_days
    retention_days || account&.retention_days
  end

  def delete_expired_data
    days = effective_retention_days
    return 0 unless days

    # Not in_batches: finding each batch in id order makes Postgres walk the
    # primary key again and again. This finds all ids in a single scan.
    expired_ids = messages.where(sent_at: ..days.days.ago).ids
    expired_ids.each_slice(DELETE_BATCH_SIZE).sum { |message_ids| delete_messages(message_ids) }
  end

  private

  # A late open or click can add an event to an expired message, or recreate
  # one already deleted, while this runs. Both deletes therefore use the same
  # ids, and the lock holds off new events for those messages in between.
  def delete_messages(message_ids)
    transaction do
      Message.where(id: message_ids).lock.pluck(:id)
      Event.where(message_id: message_ids).delete_all
      Message.where(id: message_ids).delete_all.tap do |deleted_count|
        # delete_all skips callbacks, so adjust the counter cache ourselves
        self.class.update_counters(id, messages_count: -deleted_count)
      end
    end
  end
end
