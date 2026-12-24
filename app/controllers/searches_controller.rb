# Finds events across every source of the account: the answer to "what
# happened to the email to this person?" when you don't know, or care, which
# app sent it. A pasted SES message id goes straight to that message.
class SearchesController < ApplicationController
  def show
    @query = params[:q].to_s.strip
    return if @query.blank?

    if (message = Message.where(source: sources).find_by(ses_message_id: @query))
      redirect_to source_message_path(message.source_id, message)
    else
      events = Event.where(source_id: sources.select(:id)).search(@query)
        .filter_by_params(params.permit(:date_range))
        .reverse_chronologically
        .includes(:message, :source)

      # Countless: a COUNT over a substring search is the slow part.
      @pagy, @events = pagy(:countless, events, limit: 50)
    end
  end

  private

  def sources
    Current.account.sources
  end
end
