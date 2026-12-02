class GameAssistantsController < ApplicationController
  OUT_OF_SCOPE_MESSAGE = "Я могу ответить о выбранной игре или подобрать похожие фильмы и сериалы.".freeze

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

    question = question.strip
    history = previous_turns(game)
    response = GameAssistant.new(game).reply(mode: mode, question: question, history: history)
    token = sign_latest_turn(game, history, mode, question, response)
    render json: response.merge(assistant_history: token)
  rescue GameAssistant::OutOfScope
    render json: { answer: OUT_OF_SCOPE_MESSAGE, recommendations: [], sources: [] }
  rescue GameAssistant::NotConfigured
    render json: { error: "Помощник пока недоступен." }, status: :service_unavailable
  rescue GameAssistant::Unavailable
    render json: { error: "Помощник сейчас не отвечает. Попробуйте снова." }, status: :bad_gateway
  end

  private

  def previous_turns(game)
    token = params[:assistant_history]
    return [] unless token.is_a?(String) && token.bytesize <= 65_536

    history_verifier.verified(token, purpose: history_purpose(game)) || []
  end

  def sign_latest_turn(game, history, mode, question, response)
    turns = [
      { role: "user", content: { mode: mode, question: question.presence || "Что посмотреть?" }.to_json },
      { role: "assistant", content: response.slice(:answer, :recommendations).to_json.slice(0, 1500) }
    ]
    history_verifier.generate((history + turns).last(GameAssistant::HISTORY_LIMIT), purpose: history_purpose(game))
  end

  def history_verifier
    Rails.application.message_verifier(:game_assistant_history)
  end

  def history_purpose(game)
    "#{current_user.id}:#{game.id}"
  end

  def valid_request?(mode, question)
    GameAssistant::MODES.include?(mode) && question.is_a?(String) &&
      question.length <= GameAssistant::QUESTION_LIMIT && (mode == "watch" || question.present?)
  end

  def invalid_request
    render json: { error: "Введите вопрос длиной до #{GameAssistant::QUESTION_LIMIT} символов." }, status: :unprocessable_entity
  end
end
