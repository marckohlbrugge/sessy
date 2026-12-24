class SourcesController < ApplicationController
  OVERVIEW_DATE_RANGES = %w[last_7_days last_30_days last_90_days].freeze

  before_action :set_source, only: %i[show edit update destroy]

  def index
    @sources = Current.account.sources.alphabetically

    if @sources.empty?
      @source = Current.account.sources.new(color: Current.account.sources.next_available_color)
    else
      @source_stats = Source.overview_stats(@sources)
      @daily_sent = Source.daily_sent(@sources)
    end
  end

  # A source that has never received an event has nothing to show yet: its
  # home is the setup guide until the first one arrives.
  def show
    return redirect_to source_setup_path(@source) unless @source.first_event_at?

    @date_range = OVERVIEW_DATE_RANGES.include?(params[:date_range]) ? params[:date_range] : "last_30_days"
    from, to = Event.date_range_from_params(date_range: @date_range)
    @stats = EmailStats.new(@source.events, from..to)
  end

  def new
    @source = Current.account.sources.new(color: Current.account.sources.next_available_color)
  end

  def create
    @source = Current.account.sources.new(source_params)

    if @source.save
      redirect_to source_setup_path(@source)
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @source.update(source_params)
      redirect_to edit_source_path(@source), notice: "Changes saved."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @source.destroy
    redirect_to sources_path, notice: "#{@source.name} deleted."
  end

  private

  def set_source
    @source = Current.account.sources.find(params[:id])
  end

  def source_params
    params.require(:source).permit(:name, :color, :retention_days)
  end
end
