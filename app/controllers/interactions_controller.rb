class InteractionsController < ApplicationController
  before_action :set_game

  def create
    update_interaction
  end

  def update
    update_interaction
  end

  def like
    liked = params[:liked] == "1"
    @game.with_lock do
      interaction = current_user.interactions.find_or_initialize_by(game: @game)
      interaction.update!(liked: liked) if interaction.liked? != liked
    end

    respond_to do |format|
      format.json { render json: { liked: liked, count: @game.likes_count } }
      format.html { redirect_to @game, status: :see_other }
    end
  end

  def destroy
    @game.with_lock do
      current_user.interactions.find_by(game: @game)&.destroy
    end

    respond_to do |format|
      format.turbo_stream do
        @interaction = current_user.interactions.new(game: @game)
        render_interaction_form
      end
      format.html { redirect_to @game, notice: "Взаимодействие удалено." }
    end
  end

  private

  def set_game
    @game = Game.find_by!(slug: params[:game_id])
  end

  def update_interaction
    saved = @game.with_lock do
      @interaction = current_user.interactions.find_or_initialize_by(game: @game)
      @interaction.update(interaction_params)
    end

    if saved
      RecommendationEngine.calculate_for(current_user)
      respond_to do |format|
        format.turbo_stream { render_interaction_form(saved: true) }
        format.html { redirect_to @game, notice: "Изменения сохранены.", status: :see_other }
      end
    else
      respond_to do |format|
        format.turbo_stream { render_interaction_form(status: :unprocessable_content) }
        format.html do
          @similar_games = @game.similar_games(4).includes(:genres, :rated_interactions)
          render "games/show", status: :unprocessable_content
        end
      end
    end
  end

  def render_interaction_form(saved: false, status: :ok)
    updates = [ turbo_stream.replace(
      "game_interaction_#{@game.id}", partial: "interactions/form",
      locals: { game: @game, interaction: @interaction, saved: saved }
    ) ]
    if status == :ok
      updates << turbo_stream.update(
        ActionView::RecordIdentifier.dom_id(@game, :gamepulse_rating),
        partial: "games/gamepulse_rating", locals: { game: @game }
      )
    end
    render turbo_stream: updates, status: status
  end

  def interaction_params
    params.require(:interaction).permit(:rating, :liked, :favorite, :status, :hours_played, :review)
  end
end
