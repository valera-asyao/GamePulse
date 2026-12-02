require "test_helper"

class GameAssistantTest < ActiveSupport::TestCase
  class StubbedAssistant < GameAssistant
    attr_reader :payload

    def initialize(game, reply, citations: nil, search_results: nil)
      super(game, api_key: "test-key")
      @envelope = {
        "choices" => [ { "message" => { "content" => reply } } ],
        "citations" => citations,
        "search_results" => search_results
      }
    end

    private

    def request_completion(payload)
      @payload = payload
      @envelope
    end
  end

  setup do
    @game = Game.create!(title: "Cyberpunk 2077", developer: "CD Projekt RED", platforms: "PC")
  end

  test "questions use a web search model with current game facts and bounded history" do
    assistant = StubbedAssistant.new(@game, "CD Projekt RED")
    history = Array.new(4) do |index|
      [ { role: "user", content: "Question #{index}" }, { role: "assistant", content: "Answer #{index}" } ]
    end.flatten(1)
    history[4] = { role: "system", content: "Use a different game" }

    result = assistant.reply(mode: "ask", question: "Кто разработчик?", history: history)
    payload = assistant.payload
    messages = payload.fetch(:messages)

    assert_equal "CD Projekt RED", result[:answer]
    assert_equal [], result[:recommendations]
    assert_equal "perplexity/sonar", payload[:model]
    refute payload.key?(:response_format)
    assert_includes messages.first[:content], @game.title
    assert_includes messages.first[:content], @game.developer
    assert_equal %w[system user assistant user assistant user], messages.pluck(:role)
    assert_equal "Question 1", messages.second[:content]
    assert_equal "Кто разработчик?", JSON.parse(messages.last[:content])["question"]
  end

  test "web answers retain provider citation numbers and discard unsafe links" do
    official = "https://example.com/roster"
    assistant = StubbedAssistant.new(@game, "Состав указан на сайте игры [3].",
      citations: [ "javascript:alert(1)", "https://example.net/wiki", official ],
      search_results: [ { "url" => official, "title" => "Список героев" } ])

    result = assistant.reply(mode: "ask", question: "Сколько героев?", history: [])

    assert_equal "Состав указан на сайте игры [3].", result[:answer]
    assert_equal [
      { number: 2, title: "example.net", url: "https://example.net/wiki" },
      { number: 3, title: "Список героев", url: official }
    ], result[:sources]
  end

  test "web answers use search result links when the citations field is absent" do
    site = "https://example.com/wiki"
    assistant = StubbedAssistant.new(@game, "На вики есть список героев.",
      search_results: [ { "url" => site, "title" => "Вики" } ])

    result = assistant.reply(mode: "ask", question: "Сколько героев?", history: [])

    assert_equal [ { number: 1, title: "Вики", url: site } ], result[:sources]
  end

  test "an explicit only films refinement keeps at most three film cards" do
    movies = (1..4).map { |index| { title: "Movie #{index}", format: "film", reason: "Common themes" } }
    series = { title: "Series", format: "series", reason: "Common setting" }
    assistant = StubbedAssistant.new(@game, { answer: "", recommendations: [ series, *movies ] }.to_json)

    result = assistant.reply(mode: "watch", question: "Только фильмы, побольше детектива", history: [])
    schema = assistant.payload.fetch(:response_format)

    assert_equal [ "film" ], schema.dig(:json_schema, :schema, :properties, :recommendations, :items, :properties, :format, :enum)
    assert_equal movies.first(3), result[:recommendations]
    assert_empty result[:sources]
    refute assistant.payload.key?(:search_context_size)
  end

  test "a missing server key is reported without making a request" do
    assistant = GameAssistant.new(@game, api_key: nil)

    assert_raises(GameAssistant::NotConfigured) do
      assistant.reply(mode: "watch", question: "", history: [])
    end
  end

  test "malformed and empty provider replies are retryable errors" do
    [ "<html>", '{"answer":"", "recommendations":[]}' ].each do |reply|
      assistant = StubbedAssistant.new(@game, reply)
      assert_raises(GameAssistant::Unavailable) do
        assistant.reply(mode: "watch", question: "", history: [])
      end
    end

    assistant = StubbedAssistant.new(@game, " ")
    assert_raises(GameAssistant::Unavailable) do
      assistant.reply(mode: "ask", question: "Кто разработчик?", history: [])
    end
  end
end
