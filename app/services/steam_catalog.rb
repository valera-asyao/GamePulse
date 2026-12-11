require "net/http"

class SteamCatalog
  class Unavailable < StandardError; end

  REFRESH_AFTER = 6.hours
  STEAM_STORE = "https://store.steampowered.com"
  REVIEWS_API = "https://api.steampowered.com/IUserReviewsService/GetAppReviews/v1/"
  DEALS_API = "https://api.isthereanydeal.com"

  def self.region
    ENV["STEAM_STORE_REGION"].to_s.upcase.presence || "US"
  end

  def initialize(region: self.class.region, deals_key: ENV["ITAD_API_KEY"])
    raise ArgumentError, "STEAM_STORE_REGION must be a two-letter country code" unless region.match?(/\A[A-Z]{2}\z/)

    @region = region
    @deals_key = deals_key
    @blocked_hosts = []
  end

  def refresh(game, force: false)
    now = Time.current
    offer = game.store_offer_for(@region)

    if force || offer.nil? || Time.iso8601(offer.fetch("checked_at")) < now - REFRESH_AFTER
      fetch_and_save(game, "price") do
        game.update!(store_offer: price(game.steam_app_id).merge(region: @region, checked_at: now.iso8601))
      end
    end

    if force || game.steam_reviews_checked_at.nil? || game.steam_reviews_checked_at < now - REFRESH_AFTER
      fetch_and_save(game, "reviews") do
        game.update!(steam_review_percentage: review_percentage(game.steam_app_id), steam_reviews_checked_at: now)
      end
    end
  end

  private

  def price(app_id)
    url = "#{STEAM_STORE}/app/#{app_id}/"
    response = get_json("#{STEAM_STORE}/api/appdetails", appids: app_id, cc: @region.downcase, l: "english")
    entry = response[app_id.to_s]
    raise Unavailable, "unexpected store response" unless entry.is_a?(Hash) && [ true, false ].include?(entry["success"])

    data = entry["data"] if entry["success"]
    raise Unavailable, "missing store data" if entry["success"] && !data.is_a?(Hash)

    if data&.fetch("is_free", false) == true
      return { status: "free", shop: "Steam", url: url }
    end

    steam_price = data&.dig("price_overview")
    if steam_price
      label = steam_price["final_formatted"]
      raise Unavailable, "missing Steam price" unless label.is_a?(String) && label.present?

      return { status: "paid", label: label, shop: "Steam", url: url }
    end

    other_store_price(app_id) || { status: "unavailable" }
  end

  def other_store_price(app_id)
    return if @deals_key.blank?

    lookup = get_json("#{DEALS_API}/games/lookup/v1", appid: app_id, key: @deals_key)
    return if lookup["found"] == false

    game_id = lookup.dig("game", "id")
    raise Unavailable, "missing store game ID" unless game_id.is_a?(String) && game_id.present?

    offers = request_json("#{DEALS_API}/games/prices/v3", { country: @region, key: @deals_key, vouchers: false }, body: [ game_id ])
    raise Unavailable, "unexpected offers response" unless offers.is_a?(Array)

    deals = offers.find { |offer| offer["id"] == game_id }&.fetch("deals", []) || []
    deals.sort_by { |deal| deal.dig("shop", "name") == "Steam" ? 0 : 1 }.filter_map do |deal|
      shop = deal.dig("shop", "name")
      currency = deal.dig("price", "currency")
      amount = deal.dig("price", "amountInt")
      link = URI(deal["url"].to_s)
      next unless shop.present? && currency.to_s.match?(/\A[A-Z]{3}\z/) && amount.is_a?(Integer) && amount >= 0
      next unless link.is_a?(URI::HTTPS) && link.host.present? && link.userinfo.nil?

      major, minor = amount.divmod(100)
      { status: "paid", label: format("%d.%02d %s", major, minor, currency), shop: shop, url: link.to_s }
    rescue URI::InvalidURIError
      next
    end.first
  end

  def review_percentage(app_id)
    filters = { appid: app_id, languages: [ "all" ], day_range: 0, num_per_page: 1 }
    summary = get_json(REVIEWS_API, input_json: filters.to_json).dig("response", "query_summary")
    positive = summary&.fetch("total_positive", nil)
    total = summary&.fetch("total_reviews", nil)
    unless total.is_a?(Integer) && total >= 0 && positive.is_a?(Integer) && positive.between?(0, total)
      raise Unavailable, "unexpected review totals"
    end

    (100 * positive).div(total) if total.positive?
  end

  def fetch_and_save(game, kind)
    yield
  rescue Unavailable => error
    Rails.logger.warn("Steam catalog #{kind} for app #{game.steam_app_id}: #{error.message}")
  end

  def get_json(url, **query)
    data = request_json(url, query)
    raise Unavailable, "unexpected JSON response" unless data.is_a?(Hash)

    data
  end

  def request_json(url, query, body: nil)
    uri = URI(url)
    raise Unavailable, "rate limit reached" if @blocked_hosts.include?(uri.host)

    uri.query = URI.encode_www_form(query)
    request = body.nil? ? Net::HTTP::Get.new(uri) : Net::HTTP::Post.new(uri, "Content-Type" => "application/json")
    request.body = body.to_json if body
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 4, read_timeout: 6, write_timeout: 6) do |http|
      http.request(request)
    end

    @blocked_hosts << uri.host if response.code == "429"
    raise Unavailable, "#{uri.host} returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  rescue JSON::ParserError, SocketError, IOError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => error
    raise Unavailable, "#{uri.host}: #{error.class}"
  end
end
