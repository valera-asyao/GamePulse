require "test_helper"

class SteamCatalogTest < ActiveSupport::TestCase
  class FakeCatalog < SteamCatalog
    attr_accessor :app_details, :review_summary, :deals_response
    attr_reader :requests

    def initialize(deals_key: nil)
      super(region: "US", deals_key: deals_key)
      @requests = []
    end

    private

    def request_json(url, query, body: nil)
      @requests << [ url, query, body ]
      case url
      when /appdetails/
        @app_details || raise(Unavailable, "store temporarily unavailable")
      when /GetAppReviews/
        { "response" => { "query_summary" => @review_summary } }
      when /lookup/
        { "found" => true, "game" => { "id" => "test-game" } }
      when /prices/
        @deals_response
      end
    end
  end

  setup do
    @game = Game.create!(title: "Portal 2", steam_app_id: 620, average_rating: 9.5)
    @catalog = FakeCatalog.new
    @catalog.app_details = { "620" => { "success" => true, "data" => {
      "is_free" => false, "price_overview" => { "final_formatted" => "$4.99" }
    } } }
    @catalog.review_summary = { "total_positive" => 86, "total_reviews" => 100 }
  end

  test "stores the current regional offer and converts the overall percentage without rounding the score" do
    @catalog.refresh(@game)
    @game.reload

    assert_equal "$4.99", @game.store_offer_for("US").fetch("label")
    assert_nil @game.store_offer_for("PL")
    assert_equal "8.6", @game.steam_review_score
    assert_equal 9.5, @game.average_rating
    assert_equal [ "all" ], JSON.parse(@catalog.requests.last[1][:input_json]).fetch("languages")

    @catalog.refresh(@game)
    assert_equal 2, @catalog.requests.size

    @catalog.review_summary = { "total_positive" => 100, "total_reviews" => 100 }
    @catalog.refresh(@game, force: true)
    assert_equal "10", @game.reload.steam_review_score
  end

  test "retains the last good price during an outage and distinguishes no reviews from zero positive reviews" do
    @catalog.refresh(@game)
    @catalog.app_details = nil
    @catalog.review_summary = { "total_positive" => 0, "total_reviews" => 0 }
    @catalog.refresh(@game, force: true)

    assert_equal "$4.99", @game.reload.store_offer_for("US").fetch("label")
    assert_nil @game.steam_review_score
    assert @game.steam_reviews_checked_at?

    @catalog.review_summary["total_reviews"] = 1
    @catalog.refresh(@game, force: true)
    assert_equal "0", @game.reload.steam_review_score
  end

  test "shows a free Steam game without requesting a backup offer" do
    @catalog.app_details = { "620" => { "success" => true, "data" => { "is_free" => true } } }
    @catalog.refresh(@game)

    assert_equal "free", @game.reload.store_offer_for("US").fetch("status")
    assert_equal 2, @catalog.requests.size
  end

  test "uses a regional backup store when Steam has no price" do
    catalog = FakeCatalog.new(deals_key: "test-key")
    catalog.app_details = { "620" => { "success" => false } }
    catalog.deals_response = [ { "id" => "test-game", "deals" => [
      { "shop" => { "name" => "Example Shop" }, "price" => { "currency" => "USD", "amountInt" => 599 },
        "url" => "https://example.com/portal-2" }
    ] } ]
    catalog.review_summary = @catalog.review_summary
    catalog.refresh(@game)

    offer = @game.reload.store_offer_for("US")
    assert_equal "5.99 USD", offer.fetch("label")
    assert_equal "Example Shop", offer.fetch("shop")
    assert_equal "US", catalog.requests[2][1][:country]
  end
end
