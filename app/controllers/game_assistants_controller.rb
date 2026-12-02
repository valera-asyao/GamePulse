class GameAssistantsController < ApplicationController
  rate_limit to: 8, within: 1.minute, by: -> { current_user.id }, only: :create,
    with: -> { render json: { error: "Слишком много запросов. Попробуйте через минуту." }, status: :too_many_requests }

  def show
    game = Game.find_by!(slug: params[:game_id])
    redirect_to game_path(game, anchor: "game-assistant")
  end

  def create
    game = Game.includes(:genres, :tags).find_by!(slug: params[:game_id])
    mode = params[:mode]
    question = params[:assistant_question]
    return invalid_request unless valid_request?(mode, question)

    response = GameAssistant.new(game).reply(
      mode: mode,
      question: question.strip,
      history: params[:assistant_history]
    )
    render json: response
  rescue GameAssistant::NotConfigured
    render json: { error: "Помощник пока недоступен." }, status: :service_unavailable
  rescue GameAssistant::Unavailable
    render json: { error: "Помощник сейчас не отвечает. Попробуйте снова." }, status: :bad_gateway
  end

  private

  def valid_request?(mode, question)
    GameAssistant::MODES.include?(mode) && question.is_a?(String) &&
      question.length <= GameAssistant::QUESTION_LIMIT && (mode == "watch" || question.present?)
  end

  def invalid_request
    render json: { error: "Введите вопрос длиной до #{GameAssistant::QUESTION_LIMIT} символов." }, status: :unprocessable_entity
  end
end
