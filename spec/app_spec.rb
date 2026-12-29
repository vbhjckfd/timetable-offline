require 'spec_helper'

RSpec.describe App do
  def app
    App
  end

  # Stop 80 is a real production stop and is present in ENG_NAMES
  # ("Stryiskyi market"), so the eng-name fallback has something to find.
  STOP_CODE = '80'
  # End stop 2 is likewise real, and in ENG_NAMES as "Staryi Rynok square".
  END_STOP_CODE = 2
  API_STOP_URL = "#{API_BASE}/stops/#{STOP_CODE}/static"

  def stub_stop(body:, status: 200)
    stub_request(:get, API_STOP_URL)
      .to_return(status: status, body: body, headers: { 'Content-Type' => 'application/json' })
  end

  def valid_body(transfers: nil, **extra)
    transfers ||= [
      { 'route' => '14', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE }
    ]
    { 'name' => 'Стрийський ринок', 'code' => STOP_CODE.to_i, 'transfers' => transfers }
      .merge(extra.transform_keys(&:to_s))
      .to_json
  end

  # ── GET /:code ──────────────────────────────────────────────────────────────

  describe 'GET /:code' do
    context 'with a valid stop' do
      before { stub_stop(body: valid_body) }

      it 'returns 200' do
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(200)
      end

      it 'returns SVG content type' do
        get "/#{STOP_CODE}"
        expect(last_response.content_type).to include('image/svg+xml')
      end

      it 'sets X-Robots-Tag: noindex, nofollow' do
        get "/#{STOP_CODE}"
        expect(last_response.headers['X-Robots-Tag']).to eq('noindex, nofollow')
      end

      # Cached at Cloudflare per full URL (query string included) and purged
      # with the `short` tag on every data refresh.
      it 'lets Cloudflare cache it for a day under the short and svg tags' do
        get "/#{STOP_CODE}"
        expect(last_response.headers['Cache-Control']).to eq('public, max-age=0, s-maxage=86400, stale-while-revalidate=86400')
        expect(last_response.headers['Cache-Tag']).to eq('short,svg')
      end

      it 'renders an SVG document' do
        get "/#{STOP_CODE}"
        expect(last_response.body).to include('<svg')
        expect(last_response.body).to include('</svg>')
      end

      it 'includes the stop code in the SVG body' do
        get "/#{STOP_CODE}"
        expect(last_response.body).to include(">#{STOP_CODE}</tspan>")
      end
    end

    context 'layout-3: one type with ≤3 routes' do
      before do
        stub_stop(body: valid_body(transfers: [
          { 'route' => '3', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE }
        ]))
      end

      it 'returns 200 and renders without error' do
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include('<svg')
      end
    end

    # Badge centres and sizes from the city's sign guide, in mm on the 500 mm wide plate.
    context 'badge grid of the sign guide' do
      def badges(routes)
        stub_stop(body: valid_body(transfers: routes.flat_map do |vehicle_type, names|
          names.map { |name| { 'route' => name, 'vehicle_type' => vehicle_type, 'end_stop_code' => END_STOP_CODE } }
        end))
        get "/#{STOP_CODE}"
        last_response.body.scan(/<image [^>]*x="([\d.]+)" y="([\d.]+)" width="([\d.]+)"/).map do |badge|
          x, y, size = badge.map { |n| n.to_f * 500 / 5906 }
          [(x + size / 2).round, (y + size / 2).round, size.round]
        end
      end

      it 'sets up to 3 routes in one row, trolleybuses smaller' do
        expect(badges('bus' => %w[А40])).to eq([[179, 132, 110]])
        expect(badges('tram' => %w[Т06 Т09])).to eq([[179, 132, 110], [301, 132, 110]])
        expect(badges('bus' => %w[А40 А41 А42])).to eq([[179, 132, 110], [301, 132, 110], [423, 132, 110]])
        expect(badges('trolleybus' => %w[Т24 Т25 Т27])).to eq([[179, 132, 95], [301, 132, 95], [423, 132, 95]])
      end

      it 'sets two types in a row each, electric transport first' do
        expect(badges('bus' => %w[А40 А41], 'tram' => %w[Т01 Т04])).to eq([
          [145, 78, 85], [240, 78, 85], [145, 188, 85], [240, 188, 85],
        ])
        expect(badges('bus' => %w[А40], 'trolleybus' => %w[Т24 Т27])).to eq([
          [145, 78, 73], [240, 78, 73], [145, 188, 85],
        ])
      end

      it 'wraps 4 to 8 routes of one type onto the second row' do
        wrapped = [[145, 78], [240, 78], [335, 78], [430, 78], [145, 188], [240, 188]]
        expect(badges('bus' => %w[А20 А48 А56 А58 А59 А63])).to eq(wrapped.map { |x, y| [x, y, 85] })
        expect(badges('trolleybus' => %w[Т22 Т23 Т24 Т25 Т27 Т30])).to eq(wrapped.map { |x, y| [x, y, 73] })
      end

      it 'draws trolleybuses smaller than buses on the 28 grid' do
        drawn = badges('trolleybus' => %w[Т24 Т27], 'bus' => %w[А40 А41 А42 А43 А44])
        # The first image is the vehicle pictogram.
        expect(drawn[1..2]).to eq([[105, 45, 44], [163, 45, 44]])
        expect(drawn[3]).to eq([105, 105, 50])
        expect(last_response.body).to include(%(<image xlink:href="#{icon('ico-trolleybus')}" x=))
      end
    end

    context 'layout-8: two types within capacity' do
      before do
        stub_stop(body: valid_body(transfers: [
          { 'route' => '3',  'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE },
          { 'route' => '5',  'vehicle_type' => 'tram', 'end_stop_code' => 2 },
          { 'route' => '32', 'vehicle_type' => 'bus',  'end_stop_code' => 3 },
          { 'route' => '14', 'vehicle_type' => 'bus',  'end_stop_code' => 4 },
        ]))
      end

      it 'returns 200 and renders without error' do
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include('<svg')
      end
    end

    context 'API "trolleybus" vehicle_type (real payload for stops 80/81)' do
      before do
        stub_stop(body: valid_body(transfers: [
          { 'route' => 'А03', 'vehicle_type' => 'bus',        'end_stop_code' => 320 },
          { 'route' => 'А18', 'vehicle_type' => 'bus',        'end_stop_code' => 177 },
          { 'route' => 'А57', 'vehicle_type' => 'bus',        'end_stop_code' => 417 },
          { 'route' => 'Т25', 'vehicle_type' => 'trolleybus', 'end_stop_code' => 62 },
        ]))
      end

      it 'returns 200 and renders without error' do
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include('<svg')
        expect(last_response.body).to include(icon('t25'))
      end

      # A sign shown through <img> (the stop list preview) loads nothing external.
      it 'embeds route icons instead of linking them' do
        get "/#{STOP_CODE}"
        expect(last_response.body).not_to include('xlink:href="/icons/')
      end
    end

    context 'layout-28: many routes across multiple types' do
      before do
        bus_routes = (10..23).map { |n| { 'route' => n.to_s, 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE } }
        stub_stop(body: valid_body(transfers: bus_routes + [
          { 'route' => '3',  'vehicle_type' => 'tram', 'end_stop_code' => 2 },
          { 'route' => '34', 'vehicle_type' => 'trol', 'end_stop_code' => 3 },
        ]))
      end

      it 'returns 200 and renders without error' do
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include('<svg')
      end
    end

    context 'layout-28: 22 bus routes (needs a 4th grid row)' do
      before do
        stub_stop(body: valid_body(transfers: (1..22).map do |n|
          { 'route' => n.to_s, 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE }
        end))
      end

      it 'returns 200 and renders without error' do
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include('<svg')
      end

      it 'renders all 22 route icons' do
        get "/#{STOP_CODE}"
        # Routes 1-6 normalise to 1a-6a, the rest keep their bare number.
        expect(last_response.body.scan('<image xlink:href="data:image/svg+xml').length).to eq(22)
      end

      it 'places the 22nd route on a 4th row clear of the QR block at x 4843' do
        get "/#{STOP_CODE}"
        # 4th row top = 3378.22 - 295.28, rendered as a float.
        expect(last_response.body).to match(/y="3082\.9\d*"/)
      end
    end

    context 'error handling' do
      it 'returns 400 when the API returns 400' do
        stub_request(:get, "#{API_BASE}/stops/abc/static").to_return(status: 400, body: '')
        get '/abc'
        expect(last_response.status).to eq(400)
      end

      it 'returns 503 when the API returns 500' do
        stub_stop(body: 'upstream boom', status: 500)
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(503)
      end

      it 'returns 503 when the API connection times out' do
        stub_request(:get, API_STOP_URL).to_timeout
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(503)
      end

      it 'returns 404 when the API returns 404' do
        stub_request(:get, "#{API_BASE}/stops/9999/static").to_return(status: 404, body: '')
        get '/9999'
        expect(last_response.status).to eq(404)
      end

      it 'serves an HTML 404 page carrying the og:image' do
        stub_request(:get, "#{API_BASE}/stops/9999/static").to_return(status: 404, body: '')
        get '/9999'
        expect(last_response.content_type).to include('text/html')
        expect(last_response.body).to include('og:image" content="https://offline.lad.lviv.ua/og-404.jpg')
      end

      it 'returns 503 when the API response is not valid JSON' do
        stub_stop(body: 'not json at all')
        get "/#{STOP_CODE}"
        expect(last_response.status).to eq(503)
      end
    end

    context 'stop name cleaning' do
      it 'strips known suburb prefixes' do
        body = { 'name' => 'Рудне, Центр', 'code' => STOP_CODE.to_i, 'transfers' => [
          { 'route' => '14', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE }
        ] }.to_json
        stub_stop(body: body)
        get "/#{STOP_CODE}"
        expect(last_response.body).not_to include('Рудне,')
        expect(last_response.body).to include('Центр')
      end
    end

    context 'stop name in the top left corner' do
      # The printed name and its size in mm on the 500 mm wide plate.
      def printed_name(name)
        stub_stop(body: valid_body(name: name))
        get "/#{STOP_CODE}"
        size, text = last_response.body.match(%r{<g class="header">\s*<text [^>]*font-size="([\d.]+)"[^>]*>([^<]*)</text>}).captures
        [text, (size.to_f * 500 / 5906).round(1)]
      end

      it 'prints the name' do
        expect(printed_name('Площа Ринок')).to eq(['Площа Ринок', 28.0])
      end

      it 'cuts the village off' do
        expect(printed_name('Сороки-Львівські, Озеро')).to eq(['Озеро', 28.0])
        expect(printed_name('Малі Підліски, Школа')).to eq(['Школа', 28.0])
        expect(printed_name('Зарудці, Біля Озимка')).to eq(['Біля Озимка', 28.0])
        expect(printed_name('Збиранка, Цех')).to eq(['Цех', 28.0])
        expect(printed_name('Ситихів, Народний дім')).to eq(['Народний дім', 28.0])
        expect(printed_name('Великий Дорошів, поворот на Зашків')).to eq(['Поворот на Зашків', 28.0])
      end

      it 'keeps a comma that does not follow a village' do
        expect(printed_name('Віри, Надії, Любові')).to eq(['Віри, Надії, Любові', 28.0])
      end

      it 'uses the short name only when the full one does not fit' do
        expect(printed_name('Лікувально-діагностичний центр "Виговського"')).to eq(['ЛДЦ &quot;Виговського&quot;', 28.0])
        expect(printed_name('Католицький університет')).to eq(['Католицький університет', 28.0])
      end

      it 'shrinks a long name that has no short one' do
        text, size = printed_name('Дуже довга назва зупинки, якої ще немає в місті')
        expect(text).to eq('Дуже довга назва зупинки, якої ще немає в місті')
        expect(size).to be_between(15, 25)
      end
    end
  end

  # ── ?add / ?remove ──────────────────────────────────────────────────────────

  describe 'route overrides' do
    before do
      stub_stop(body: valid_body(transfers: [
        { 'route' => 'А46', 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE },
        { 'route' => 'Т03', 'vehicle_type' => 'trolleybus', 'end_stop_code' => END_STOP_CODE },
      ]))
    end

    it 'drops a removed route from the sticker' do
      get "/#{STOP_CODE}?remove=T03"
      expect(last_response.body).to include(icon('46'))
      expect(last_response.body).not_to include(icon('t3'))
    end

    it 'draws an added route on the sticker' do
      get "/#{STOP_CODE}?add=T02"
      expect(last_response.body).to include(icon('t2'))
    end

    it 'applies both params at once' do
      get "/#{STOP_CODE}?add=A47,T02&remove=T03,A46"
      expect(last_response.body).to include(icon('47a'))
      expect(last_response.body).to include(icon('t2'))
      expect(last_response.body).not_to include(icon('46'))
      expect(last_response.body).not_to include(icon('t3'))
    end

    it 'applies the overrides to the schema too' do
      get "/#{STOP_CODE}/schema?add=T02&remove=T03"
      expect(last_response.body).to include(icon('t2'))
      expect(last_response.body).not_to include(icon('t3'))
    end

    it 'renders a stop stripped down to a single route' do
      get "/#{STOP_CODE}?remove=A46"
      expect(last_response.status).to eq(200)
      expect(last_response.body).to include('<svg')
    end

    it 'ignores a route name that is not a plain badge' do
      get "/#{STOP_CODE}?add=%2E%2E%2F%2E%2E%2Fsecret"
      expect(last_response.status).to eq(200)
      expect(last_response.body).not_to include('secret')
    end

    it 'keeps only the listed routes' do
      get "/#{STOP_CODE}?only=T03"
      expect(last_response.body).to include(icon('t3'))
      expect(last_response.body).not_to include(icon('46'))
    end

    it 'draws a listed route the stop does not serve' do
      get "/#{STOP_CODE}?only=A46,T02"
      expect(last_response.body).to include(icon('46'))
      expect(last_response.body).to include(icon('t2'))
      expect(last_response.body).not_to include(icon('t3'))
    end

    it 'applies only alongside add on the schema' do
      get "/#{STOP_CODE}/schema?only=A46&add=T02"
      expect(last_response.body).to include(icon('46'))
      expect(last_response.body).to include(icon('t2'))
      expect(last_response.body).not_to include(icon('t3'))
    end
  end

  # ── GET /:code/schema ───────────────────────────────────────────────────────

  describe 'GET /:code/schema' do
    # The drawing is 8-16 MB of SVG; Cloud Run bills egress on what leaves the origin.
    it 'gzips the drawing when the client accepts it' do
      stub_stop(body: valid_body)
      get "/#{STOP_CODE}/schema", {}, 'HTTP_ACCEPT_ENCODING' => 'gzip'
      expect(last_response.headers['content-encoding']).to eq('gzip')
      expect(Zlib.gunzip(last_response.body)).to include('id="stop-qr"')
    end

    it 'carries the QR code to the stop page' do
      stub_stop(body: valid_body)
      get "/#{STOP_CODE}/schema"
      expect(last_response.body).to include('id="stop-qr"')
    end

    context 'with a tram line on the drawing' do
      before do
        stub_stop(body: valid_body(transfers: [
          { 'route' => '6', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE },
        ]))
      end

      it 'fades nothing by default' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.body).not_to include('opacity: 0.2')
      end

      it 'fades the other lines and leaves its own with ?fade=1' do
        get "/#{STOP_CODE}/schema?fade=1"
        expect(last_response.body).to include('#scheme-routes [stroke="#0c67b1"]')
        expect(last_response.body).not_to include('[stroke="#933d90"]')
      end

      it 'fades nothing with ?fade=0' do
        get "/#{STOP_CODE}/schema?fade=0"
        expect(last_response.body).not_to include('opacity: 0.2')
      end
    end

    it 'fades nothing for a stop whose routes are not on the drawing, even with ?fade=1' do
      stub_stop(body: valid_body)
      get "/#{STOP_CODE}/schema?fade=1"
      expect(last_response.body).not_to include('opacity: 0.2')
    end

    context 'with trams and trolleybuses at one stop' do
      before do
        stub_stop(body: valid_body(transfers: [
          { 'route' => '6', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE },
          { 'route' => 'Т22', 'vehicle_type' => 'trolleybus', 'end_stop_code' => END_STOP_CODE },
        ]))
      end

      it 'puts the trolleybus directions below the tram ones, not on top of them' do
        get "/#{STOP_CODE}/schema"
        # Tram section stays at its own y; the trolleybus one (drawn at 1384.36) lands one
        # tram row and a section gap lower, at 873 + 325.41 + 119.87.
        expect(last_response.body).to include('translate(0, 0.0)')
        expect(last_response.body).to include('translate(0, -66.08)')
      end
    end

    context 'with more bus routes than the direction column has room for' do
      before do
        stub_stop(body: valid_body(transfers: (11..32).map do |n|
          { 'route' => "А#{n}", 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE }
        end))
      end

      it 'scales the column down rather than run it into the legend' do
        get "/#{STOP_CODE}/schema"
        scale = last_response.body[/translate\(7141\.71, 813\.0\) scale\(([\d.]+)\)/, 1]
        expect(scale.to_f).to be_between(0.5, 0.99)
      end
    end

    context 'with a valid stop' do
      before { stub_stop(body: valid_body) }

      it 'returns 200' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.status).to eq(200)
      end

      it 'returns SVG content type' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.content_type).to include('image/svg+xml')
      end

      it 'sets X-Robots-Tag: noindex, nofollow' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.headers['X-Robots-Tag']).to eq('noindex, nofollow')
      end

      it 'lets Cloudflare cache it for a day under the short and svg tags' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.headers['Cache-Control']).to include('s-maxage=86400')
        expect(last_response.headers['Cache-Tag']).to eq('short,svg')
      end

      it 'does not cache an unknown stop' do
        stub_stop(body: '{}', status: 404)
        get "/#{STOP_CODE}/schema"
        expect(last_response.status).to eq(404)
        expect(last_response.headers['Cache-Control']).to include('no-store')
        expect(last_response.headers['Cache-Tag']).to be_nil
      end

      it 'renders an SVG document' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.body).to include('<svg')
        expect(last_response.body).to include('</svg>')
      end

      it 'includes the English stop name' do
        get "/#{STOP_CODE}/schema"
        expect(last_response.body).to include('Stryiskyi market')
      end
    end

    context 'English stop name resolution' do
      # 182 of the API's 993 stops are absent from eng_names.rb; this used to
      # raise NoMethodError on nil and 500.
      it 'renders a stop that is in neither the API nor eng_names.rb' do
        stub_request(:get, "#{API_BASE}/stops/999999/static")
          .to_return(status: 200, body: valid_body, headers: { 'Content-Type' => 'application/json' })

        get '/999999/schema'
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include('<svg')
      end

      it 'uses the API eng_name for a stop missing from eng_names.rb' do
        stub_request(:get, "#{API_BASE}/stops/999999/static")
          .to_return(status: 200, body: valid_body(eng_name: 'Brand New Stop'),
                     headers: { 'Content-Type' => 'application/json' })

        get '/999999/schema'
        expect(last_response.body).to include('Brand New Stop')
      end

      # eng_names.rb has stop 80 as "Stryiskyi market"; the API wins.
      it 'prefers the API eng_name over the stale eng_names.rb entry' do
        stub_stop(body: valid_body(
          eng_name: 'Lem Square',
          transfers: [{ 'route' => '14', 'vehicle_type' => 'tram', 'end_stop_code' => 999999 }]
        ))

        get "/#{STOP_CODE}/schema"
        expect(last_response.body).to include('Lem Square')
        expect(last_response.body).not_to include('Stryiskyi market')
      end

      it 'prefers the API end_stop_eng_name over the stale eng_names.rb entry' do
        stub_stop(body: valid_body(transfers: [
          { 'route' => '14', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE,
            'end_stop_eng_name' => 'Renamed Terminus' }
        ]))

        get "/#{STOP_CODE}/schema"
        expect(last_response.body).to include('Renamed Terminus')
      end
    end

    context 'error handling' do
      it 'returns 400 when the API returns 400' do
        stub_request(:get, "#{API_BASE}/stops/abc/static").to_return(status: 400, body: '')
        get '/abc/schema'
        expect(last_response.status).to eq(400)
      end

      it 'returns 404 when the API returns 404' do
        stub_request(:get, "#{API_BASE}/stops/9999/static").to_return(status: 404, body: '')
        get '/9999/schema'
        expect(last_response.status).to eq(404)
      end

      it 'returns 503 when the API response is not valid JSON' do
        stub_stop(body: 'not json')
        get "/#{STOP_CODE}/schema"
        expect(last_response.status).to eq(503)
      end
    end
  end

  # ── upstream request construction ───────────────────────────────────────────

  # ── GET /:code/schema pin ──────────────────────────────────────────────────

  describe 'GET /:code/schema you-are-here pin' do
    it 'pins the stop where its name sits on the drawing' do
      transfers = [{ 'route' => 'Т25', 'vehicle_type' => 'trolleybus', 'end_stop_code' => END_STOP_CODE }]
      stub_stop(body: valid_body(transfers: transfers))
      get "/#{STOP_CODE}/schema"
      expect(last_response.body.scan('fil84 you-are-here"').length).to eq(1)
    end

    it 'finds the pin of a stop whose name is corrected' do
      stub_stop(body: valid_body(name: 'Коновальця'))
      get "/#{STOP_CODE}/schema"
      expect(last_response.body).to include('Коновальця, музей Труша', 'you-are-here" cx="2370.4" cy="4675.8"')
    end

    it 'keeps only the pin on the stop\'s own line when its name sits on two' do
      transfers = [{ 'route' => 'Т02', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE }]
      stub_stop(body: valid_body(name: 'Залізняка', transfers: transfers))
      get "/#{STOP_CODE}/schema"
      expect(last_response.body.scan('fil84 you-are-here"').length).to eq(1)
    end

    it 'keeps every pin of the name when none is on the stop\'s lines' do
      transfers = [{ 'route' => 'А33', 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE }]
      stub_stop(body: valid_body(name: 'Залізняка', transfers: transfers))
      get "/#{STOP_CODE}/schema"
      expect(last_response.body.scan('fil84 you-are-here"').length).to eq(2)
    end

    it 'places a hand-pinned stop by its code, not its name' do
      stub_request(:get, "#{API_BASE}/stops/474/static")
        .to_return(status: 200, body: valid_body(name: 'Бандери', code: 474),
                   headers: { 'Content-Type' => 'application/json' })
      get '/474/schema'
      expect(last_response.body).to include('you-are-here" cx="3237.3" cy="3846.9"')
      expect(last_response.body.scan('fil84 you-are-here"').length).to eq(1)
    end

    it 'points a stop off the drawing at the pinned stop nearby' do
      transfers = [{ 'route' => 'А51', 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE }]
      stub_request(:get, "#{API_BASE}/stops/773/static")
        .to_return(status: 200, body: valid_body(name: 'Насінна', code: 773, transfers: transfers),
                   headers: { 'Content-Type' => 'application/json' })
      get '/773/schema'
      expect(last_response.body).to include('stroke-dasharray')
      expect(last_response.body).to include('Найближча зупинка на схемі: «Скнилівський парк», ≈330 м')
      expect(last_response.body).to include('Nearest stop on the map: Sknylivskyi park, ≈330 m')
      expect(last_response.body).not_to include('fil84 you-are-here"')
    end

    it 'pins Словацького on the drawing\'s renamed label' do
      transfers = [{ 'route' => 'А92', 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE }]
      stub_request(:get, "#{API_BASE}/stops/8/static")
        .to_return(status: 200, body: valid_body(name: 'Словацького', code: 8, transfers: transfers),
                   headers: { 'Content-Type' => 'application/json' })
      get '/8/schema'
      expect(last_response.body).to include('>Словацького</text>')
      expect(last_response.body).to include('you-are-here" cx="3848.3" cy="3655.5"')
      expect(last_response.body).not_to include('Найближча зупинка на схемі')
    end

    it 'pins Станція Сихів 385 on the label that was Колодязна' do
      transfers = [{ 'route' => 'Т31', 'vehicle_type' => 'tram', 'end_stop_code' => END_STOP_CODE }]
      stub_request(:get, "#{API_BASE}/stops/385/static")
        .to_return(status: 200, body: valid_body(name: 'Станція Сихів', code: 385, transfers: transfers),
                   headers: { 'Content-Type' => 'application/json' })
      get '/385/schema'
      expect(last_response.body).to include('>Станція Сихів</text>')
      expect(last_response.body).to include('you-are-here" cx="6377.0" cy="5590.5"')
      expect(last_response.body.scan('fil84 you-are-here"').length).to eq(1)
    end

    it 'shrinks a longer stop code to fit the title pin' do
      stub_stop(body: valid_body(code: 1001))
      get "/#{STOP_CODE}/schema"
      expect(last_response.body).to include('style="font-size:140px">1001</text>')
    end

    it 'draws no pin for a name the drawing does not carry' do
      stub_stop(body: valid_body(name: 'Нема такої зупинки'))
      get "/#{STOP_CODE}/schema"
      expect(last_response.body).not_to include('fil84 you-are-here"')
    end
  end

  describe 'GET /:code/schema-1' do
    it 'redirects to /:code/schema, keeping the query' do
      get "/#{STOP_CODE}/schema-1?only=A46"
      expect(last_response.status).to eq(301)
      expect(last_response.headers['Location']).to end_with("/#{STOP_CODE}/schema?only=A46")
    end
  end

  describe 'Cyrillic route letters in the query' do
    it 'redirects Cyrillic А and Т to their Latin twins' do
      get "/#{STOP_CODE}/schema?only=%D0%9033,%D0%A233&fade=1"
      expect(last_response.status).to eq(301)
      expect(last_response.headers['Location']).to end_with("/#{STOP_CODE}/schema?only=A33,T33&fade=1")
    end

    it 'catches lowercase percent-encoding too' do
      get "/#{STOP_CODE}/schedule?route=%d0%a233"
      expect(last_response.status).to eq(301)
      expect(last_response.headers['Location']).to end_with("/#{STOP_CODE}/schedule?route=T33")
    end

    it 'leaves Latin queries alone' do
      stub_stop(body: valid_body)
      get "/#{STOP_CODE}?only=A33"
      expect(last_response.status).to eq(200)
    end
  end

  describe 'upstream URL construction' do
    it 'percent-encodes the stop code instead of interpolating it raw' do
      escaped = stub_request(:get, "#{API_BASE}/stops/%D0%90/static")
                  .to_return(status: 404, body: '')

      get '/%D0%90' # Cyrillic А

      expect(last_response.status).to eq(404)
      expect(escaped).to have_been_requested
    end

    # Sinatra 4 mounts Rack::Protection::PathTraversal, which normalises the
    # path before routing, so ../ never reaches params. url_encode is the second
    # layer, in case that middleware is ever dropped.
    it 'does not let an encoded ../ reach the upstream path' do
      stub_request(:get, %r{#{API_BASE}/stops/.*/static}).to_return(status: 404, body: '')

      get '/..%2F..%2Fadmin'

      expect(WebMock).not_to have_requested(:get, %r{/stops/\.\.})
    end
  end

  # ── GET /:code/panel ────────────────────────────────────────────────────────

  describe 'GET /:code/panel' do
    before { stub_stop(body: valid_body(eng_name: 'Stryiskyi market')) }

    it 'renders a 4000 mm plate with code, QR and both names in NatGrotesk' do
      get "/#{STOP_CODE}/panel"

      expect(last_response.status).to eq(200)
      expect(last_response.content_type).to include('image/svg+xml')
      expect(last_response.body).to include('width="4000mm"', 'lad.lviv.ua/80', 'id="stop-qr"',
                                            'Стрийський ринок', 'Stryiskyi market', 'data:font/otf;base64,')
    end

    it 'drops the divider when the stop has no English name' do
      stub_stop(body: valid_body(eng_name: ''))
      stub_const('ENG_NAMES_BY_CODE', {})

      get "/#{STOP_CODE}/panel"
      expect(last_response.body).to include('text-anchor="middle"')
      expect(last_response.body).not_to include('text-anchor="end"')
    end

    it 'renders a 3000 mm plate for 4 m shelters' do
      get "/#{STOP_CODE}/panel?length=4"
      expect(last_response.body).to include('width="3000mm"')
    end
  end

  # ── SVG well-formedness ─────────────────────────────────────────────────────

  describe 'SVG output' do
    before do
      stub_stop(body: valid_body(transfers: (1..12).map do |n|
        { 'route' => n.to_s, 'vehicle_type' => 'bus', 'end_stop_code' => END_STOP_CODE }
      end))
    end

    it 'emits no empty transform values' do
      get "/#{STOP_CODE}"
      expect(last_response.body).not_to include('translate(0, )')
    end
  end

  # ── QR code generation ──────────────────────────────────────────────────────

  describe 'QR code generation' do
    before { stub_stop(body: valid_body) }

    it 'embeds an SVG QR code in the layout' do
      get "/#{STOP_CODE}"
      expect(last_response.body).to include('lad.lviv.ua')
    end

    # The sign guide: link 140 mm from the left on a line 20 mm above the plate's
    # bottom edge, a 70 mm QR code on the same line, 20 mm from the right.
    it 'sets the site link and the QR code where the sign guide has them' do
      get "/#{STOP_CODE}"
      mm = ->(px) { (px.to_f * 500 / 5906).round }
      link = last_response.body.match(/<g class="footer">\s*<text x="([\d.]+)" y="([\d.]+)"/)
      expect(link.captures.map(&mm)).to eq([140, 330])

      x, y, scale, side = last_response.body.match(
        /<g class="qrcode" transform="translate\(([\d.]+), ([\d.]+)\) scale\(([\d.]+)\)">\s*<svg [^>]*?width="(\d+)"/
      ).captures
      expect([mm.(x), mm.(y), mm.(scale.to_f * side.to_f)]).to eq([410, 260, 70])
    end
  end

  # ── GET /:code/schedule ─────────────────────────────────────────────────────

  describe 'GET /:code/schedule' do
    def route_stop(code, name, lat, times = nil)
      { 'code' => code, 'name' => name, 'loc' => [lat, 24.0], 'transfers' => [],
        'schedule' => times ? { 'workday' => times, 'weekend' => ['07:15'] } : {} }
    end

    def stub_route(id, stops)
      stub_request(:get, "#{API_BASE}/routes/static/#{id}")
        .to_return(status: 200, body: { 'stops' => [stops] }.to_json,
                   headers: { 'Content-Type' => 'application/json' })
    end

    let(:transfers) { [{ 'id' => 7, 'route' => 'Т03', 'vehicle_type' => 'tram', 'direction_id' => 0, 'color' => '#50B056' }] }

    before do
      stub_stop(body: valid_body(transfers: transfers))
      stub_closest([])
      stub_request(:get, "#{API_BASE}/stops.json").to_return(status: 200, body: '[]')
    end

    # eng_names.rb has stop 27 under an old name; the API's list of stops wins.
    it 'lists the stops ahead under their current English names' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13]), route_stop(27, 'Площа Лема', 49.8043)])
      stops = stub_request(:get, "#{API_BASE}/stops.json").to_return(status: 200, body: [{ 'code' => 27, 'eng_name' => 'Lem square' }].to_json)
      get "/#{STOP_CODE}/schedule"
      expect(last_response.body).to include('>Lem Square<')
      expect(last_response.body).not_to include(">#{ENG_NAMES_BY_CODE.fetch(27)}<")

      # Old names would stay on the sheet for as long as it is cached.
      remove_request_stub(stops)
      stub_request(:get, "#{API_BASE}/stops.json").to_return(status: 500)
      get "/#{STOP_CODE}/schedule"
      expect(last_response.status).to eq(503)
    end

    it 'renders departures and minutes to the next stop' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13 06:25 23:50]),
                     route_stop(81, 'Наступна', 49.8043)])
      get "/#{STOP_CODE}/schedule"
      expect(last_response.status).to eq(200)
      expect(last_response.content_type).to include('image/svg+xml')
      expect(last_response.body).to include('Наступна', '>13<', '>25<', '>50<')
    end

    it 'skips suburb stops between the ends of the line, behind a gap row' do
      stub_route(7, [route_stop(80, 'Рудно, Семінарія', 49.8, %w[06:13]),
                     route_stop(81, 'Рудно, Шевченка', 49.804),
                     route_stop(82, 'Рудно, Лисенка', 49.808),
                     route_stop(83, 'Городоцька, Метро', 49.812),
                     route_stop(84, 'Брюховичі, Лісова', 49.816),
                     route_stop(85, 'Брюховичі, Кінцева', 49.82)])
      get "/#{STOP_CODE}/schedule"
      body = last_response.body
      expect(body).not_to include('Шевченка', 'Лисенка', 'Лісова')
      expect(body).to include('Городоцька, Метро', 'Брюховичі, Кінцева')
      expect(body.scan('>…<').length).to eq(2)
    end

    it 'lists a stop once when the line ends on two same-named stops' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13]),
                     route_stop(81, 'Остряниці', 49.804),
                     route_stop(82, 'Залізничний вокзал Підзамче', 49.808),
                     route_stop(83, 'Залізничний вокзал Підзамче', 49.8082)])
      get "/#{STOP_CODE}/schedule"
      expect(last_response.body.scan('Вокзал Підзамче').length).to eq(1)
    end

    it 'fixes API stop names and lists long ones by their short names' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13]),
                     route_stop(81, 'Лисиничі.Героїв Крут', 49.804),
                     route_stop(82, 'Ребілітаційний центр Незламні', 49.808),
                     route_stop(83, 'Залізничний вокзал Підзамче', 49.812)])
      get "/#{STOP_CODE}/schedule"
      body = last_response.body
      expect(body).not_to include('Героїв Крут', 'Ребілітаційний', 'Залізничний')
      expect(body).to include('Центр «Незламні»', 'Вокзал Підзамче')
    end

    it 'keeps the minutes badge of a long stop name inside the sheet' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13]),
                     route_stop(81, 'Палац культури Гната Хоткевича', 49.85)])
      get "/#{STOP_CODE}/schedule"
      x, label = last_response.body.match(/translate\(([\d.]+) 0\)" class="fil3">.*?<text x="([\d.]+)"[^>]*>min</m).captures.map(&:to_f)
      expect(x + label + roadua_width('min', 27)).to be <= 3480 - 2869.92 + 0.01
    end

    it 'splits the weekend into Saturday and Sunday when they run different timetables' do
      first = route_stop(80, 'Стрийський ринок', 49.8, %w[06:13])
      first['schedule'].merge!('saturday' => %w[07:41], 'sunday' => %w[08:52], 'weekend' => %w[07:41 08:52])
      stub_route(7, [first, route_stop(81, 'Наступна', 49.8043)])
      get "/#{STOP_CODE}/schedule"
      expect(last_response.body).to include('Субота', 'Неділя', '>41<', '>52<')
      expect(last_response.body).not_to include('Вихідні')
    end

    it 'keeps one weekend column when Saturday and Sunday match' do
      first = route_stop(80, 'Стрийський ринок', 49.8, %w[06:13])
      first['schedule'].merge!('saturday' => %w[07:41], 'sunday' => %w[07:41], 'weekend' => %w[07:41])
      stub_route(7, [first, route_stop(81, 'Наступна', 49.8043)])
      get "/#{STOP_CODE}/schedule"
      expect(last_response.body).to include('Вихідні', '>41<')
      expect(last_response.body).not_to include('Субота')
    end

    def stub_closest(stops)
      stub_request(:get, %r{\A#{API_BASE}/closest}).to_return(
        status: 200, body: stops.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    it 'draws same-kind lanes in their colour and nearby other-kind interchanges, never buses' do
      first = route_stop(80, 'Стрийський ринок', 49.8, %w[06:13])
      first['transfers'] = [{ 'route' => 'Т08', 'vehicle_type' => 'tram', 'color' => '#919191' },
                            { 'route' => 'А07', 'vehicle_type' => 'bus', 'color' => '#0E4F95' }]
      stub_route(7, [first, route_stop(81, 'Наступна', 49.8043)])
      stub_closest([{ 'code' => 291, 'distance_meters' => 91, 'routes' => %w[Т25 А03] },
                    { 'code' => 39, 'distance_meters' => 90, 'routes' => %w[А03] },
                    { 'code' => 500, 'distance_meters' => 400, 'routes' => %w[Т24] }])
      stub_request(:get, "#{API_BASE}/stops/291/static").to_return(
        status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { 'transfers' => [{ 'route' => 'Т25', 'vehicle_type' => 'trolleybus', 'color' => '#E85222' },
                                { 'route' => 'А03', 'vehicle_type' => 'bus', 'color' => '#0E4F96' }] }.to_json)
      get "/#{STOP_CODE}/schedule"
      expect(last_response.body).to include('stroke="#919191"', 'fill="#E85222"', icon('ico-trolleybus-grey'))
      expect(last_response.body).not_to include('#0E4F95', '#0E4F96')
      expect(a_request(:get, "#{API_BASE}/stops/39/static")).not_to have_been_made
      expect(a_request(:get, "#{API_BASE}/stops/500/static")).not_to have_been_made
    end

    it 'runs a same-kind lane on through a stop where that route halts at a pole nearby' do
      t06 = { 'route' => 'Т06', 'vehicle_type' => 'tram', 'color' => '#123456' }
      stops = (0...3).map { |k| route_stop(80 + k, "Зупинка #{k}", 49.8 + 0.004 * k, k.zero? ? %w[06:13] : nil) }
      stops[0]['transfers'] = stops[2]['transfers'] = [t06]
      stub_route(7, stops)
      stub_closest([{ 'code' => 34, 'distance_meters' => 52, 'routes' => %w[Т06] }])
      stub_request(:get, "#{API_BASE}/stops/34/static").to_return(
        status: 200, headers: { 'Content-Type' => 'application/json' }, body: { 'transfers' => [t06] }.to_json)
      get "/#{STOP_CODE}/schedule"
      expect(last_response.body).not_to include('<circle cx="2813.54"')
    end

    context 'for a bus' do
      let(:transfers) { [{ 'id' => 94, 'route' => 'А03', 'vehicle_type' => 'bus', 'direction_id' => 0, 'color' => '#0E4F95' }] }

      it 'renders with its route sign and only tram and trolleybus interchanges' do
        first = route_stop(80, 'Стрийський ринок', 49.8, %w[06:13])
        first['transfers'] = [{ 'route' => 'Т25', 'vehicle_type' => 'trolleybus', 'color' => '#E85222' },
                              { 'route' => 'А18', 'vehicle_type' => 'bus', 'color' => '#0E4F96' }]
        stub_route(94, [first, route_stop(81, 'Наступна', 49.8043)])
        get "/#{STOP_CODE}/schedule"
        expect(last_response.status).to eq(200)
        expect(last_response.body).to include(icon('ico-bus'), icon('3a'), 'fill="#E85222"')
        expect(last_response.body).not_to include('#0E4F96', '>А03<')
      end
    end

    it 'dashes the line and the lanes running alongside across a gap in a long stop list' do
      alongside = { 'route' => 'Т06', 'vehicle_type' => 'tram', 'color' => '#123456' }
      stops = (0...30).map { |k| route_stop(80 + k, "Зупинка #{k}", 49.8 + 0.004 * k, k.zero? ? %w[06:13] : nil) }
      stops.each { |s| s['transfers'] = [alongside] }
      stub_route(7, stops)
      get "/#{STOP_CODE}/schedule"
      dashed = last_response.body.scan(/<line [^>]*stroke-dasharray[^>]*>/)
      expect(dashed.grep(/stroke="#50B056"/)).not_to be_empty
      expect(dashed.grep(/stroke="#123456"/)).not_to be_empty
    end

    it 'slants the lead of a group sitting under badges of lanes that just ended' do
      tram = ->(n) { { 'route' => "Т0#{n}", 'vehicle_type' => 'tram', 'color' => '#12345%d' % n } }
      stops = (0...4).map { |k| route_stop(80 + k, "Зупинка #{k}", 49.8 + 0.004 * k, k.zero? ? %w[06:13] : nil) }
      stops[0]['transfers'] = stops[1]['transfers'] = [tram.(4), tram.(5), tram.(6)]
      stops[2]['transfers'] = [{ 'route' => 'Т25', 'vehicle_type' => 'trolleybus', 'color' => '#E85222' }]
      stub_route(7, stops)
      get "/#{STOP_CODE}/schedule"
      leads = last_response.body.scan(/<line x1="-6" y1="0" x2="-24.4" y2="([\d.]+)"/).flatten.map(&:to_f)
      expect(leads).not_to be_empty
      expect(leads).to all(be > 0)
    end

    it 'still renders when the nearby lookup fails' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13]), route_stop(81, 'Наступна', 49.8043)])
      stub_request(:get, %r{\A#{API_BASE}/closest}).to_return(status: 500)
      get "/#{STOP_CODE}/schedule"
      expect(last_response.status).to eq(200)
    end

    it 'filters by ?route=' do
      stub_route(7, [route_stop(80, 'Стрийський ринок', 49.8, %w[06:13]), route_stop(81, 'Наступна', 49.8043)])
      get "/#{STOP_CODE}/schedule", route: 'T99'
      expect(last_response.status).to eq(404)
    end

    it '404s when the stop is not a terminal of the route' do
      stub_route(7, [route_stop(79, 'Перша', 49.79, %w[06:13]), route_stop(80, 'Стрийський ринок', 49.8)])
      get "/#{STOP_CODE}/schedule"
      expect(last_response.status).to eq(404)
    end
  end

  # ── GET /route/:name ────────────────────────────────────────────────────────

  describe 'GET /route/:name' do
    def line_stop(code, name, lat, **extra)
      { 'code' => code, 'name' => name, 'loc' => [lat, 24.0], 'transfers' => [], 'rail_station' => nil }
        .merge(extra.transform_keys(&:to_s))
    end

    def stub_line(out, back, status: 200, **extra)
      body = { 'route_short_name' => 'Тр30', 'type' => 'trolleybus', 'color' => '#EF88AA', 'text_color' => '#000000', 'stops' => [out, back] }
      stub_request(:get, "#{API_BASE}/routes/static/T30")
        .to_return(status: status, body: body.merge(extra.transform_keys(&:to_s)).to_json)
    end

    def stub_all_stops(*stops)
      stub_request(:get, "#{API_BASE}/stops.json").to_return(status: 200, body: stops.to_json)
    end

    let(:there) { [line_stop(9001, 'Початок', 49.80), line_stop(9002, 'Середина', 49.81), line_stop(9003, 'Кінець', 49.82)] }

    before do
      stub_all_stops({ 'code' => 9002, 'eng_name' => 'Middle', 'location' => [49.81, 24.0], 'routes' => ['Т30'] })
      stub_request(:get, "#{API_BASE}/routes.json").to_return(status: 200, body: [
        { 'short_name' => 'Т02', 'type' => 'tram', 'color' => '#93573D' },
        { 'short_name' => 'Т09', 'type' => 'tram', 'color' => '#26602C' },
        { 'short_name' => 'Тр22', 'type' => 'trolleybus', 'color' => '#3E9B7D' },
        { 'short_name' => 'Тр30', 'type' => 'trolleybus', 'color' => '#EF88AA' },
        { 'short_name' => 'А46', 'type' => 'bus', 'color' => '#0E4F95' }
      ].to_json)
    end

    it 'draws the route badge and every stop in both languages' do
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.status).to eq(200)
      expect(last_response.content_type).to include('image/svg+xml')
      expect(last_response.headers['Cache-Tag']).to eq('short,svg')
      expect(last_response.body).to include(icon('t30'), '>Початок<', '>Середина<', '>Middle<', '>Кінець<')
    end

    it 'is 710 mm long like the city plates, or as long as ?length= asks within reason' do
      stub_line(there, there.reverse)
      { '' => 710, '?length=1500' => 1500, '?length=junk' => 710, '?length=99999' => 3000 }.each do |query, mm|
        get "/route/T30#{query}"
        expect(last_response.body).to include(%(width="#{mm}mm" height="230mm" viewBox="0 0 #{mm} 230"))
      end
    end

    context 'with a line of 40 stops' do
      let(:long) { (0...40).map { |i| line_stop(9100 + i, "Зупинка #{i}.", 49.70 + i * 0.005) } }

      before do
        stub_all_stops({ 'code' => 9107, 'eng_name' => '', 'location' => [49.735, 24.0], 'routes' => %w[А46 А47 Т30] })
        stub_line(long, long.reverse)
      end

      it 'gets a plate long enough for the names unless ?length= says otherwise' do
        get '/route/T30'
        expect(last_response.body).to include('width="1054mm" height="230mm"')
        get '/route/T30?length=710'
        expect(last_response.body).to include('width="710mm" height="230mm"')
      end

      it 'keeps the ends and the busiest stops with ?stops=key, and says so' do
        get '/route/T30?stops=key'
        body = last_response.body
        expect(body).to include('width="710mm"', '>Зупинка 0.<', '>Зупинка 7.<', '>Зупинка 39.<', '>Основні зупинки<')
        expect(body.scan(/>Зупинка \d+\.</).length).to eq(18)
        expect(body).not_to include('>Зупинка 6.<')
        expect(body).not_to include('>Зупинка 8.<')
      end

      it 'draws every stop without ?stops=key' do
        get '/route/T30'
        expect(last_response.body.scan(/>Зупинка \d+\.</).length).to eq(40)
        expect(last_response.body).not_to include('Основні зупинки')
      end
    end

    it 'leaves nothing out of a short line with ?stops=key' do
      stub_line(there, there.reverse)
      get '/route/T30?stops=key'
      expect(last_response.body).to include('>Середина<')
      expect(last_response.body).not_to include('Основні зупинки')
    end

    it 'shows trams and trolleybuses at poles within 150 m, never buses or the route itself' do
      stub_all_stops({ 'code' => 1, 'eng_name' => '', 'location' => [49.811, 24.0], 'routes' => %w[Т02 А46 Т30] },
                     { 'code' => 2, 'eng_name' => '', 'location' => [49.813, 24.0], 'routes' => ['Т09'] })
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).to include(icon('t2'))
      expect(last_response.body).not_to include(icon('t9'))
      expect(last_response.body).not_to include(icon('46'))
      expect(last_response.body.scan(icon('t30')).length).to eq(1)
    end

    it 'runs a route of the same kind alongside, with its badge once' do
      stub_all_stops({ 'code' => 9001, 'eng_name' => '', 'location' => [49.80, 24.0], 'routes' => ['Т22'] },
                     { 'code' => 9002, 'eng_name' => '', 'location' => [49.81, 24.0], 'routes' => ['Т22'] })
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body.scan(/class="lane"[^>]*stroke="#3E9B7D"/).length).to eq(1)
      expect(last_response.body.scan(icon('t22')).length).to eq(1)
    end

    it 'still draws when the API has a stop without a location' do
      stub_all_stops({ 'code' => 1, 'eng_name' => '', 'location' => nil, 'routes' => ['Т02'] })
      there[1]['loc'] = nil
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.status).to eq(200)
    end

    it 'names the train station near a stop' do
      there[1]['rail_station'] = { 'name' => 'Коновальця', 'distance' => 255 }
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).to include('>Коновальця</text>')
    end

    it 'ties transfers to their stop with a dotted line when lanes push them far below it' do
      ties = -> { last_response.body.scan('class="tie"').length }
      tram = { 'code' => 1, 'eng_name' => '', 'location' => [49.82, 24.0], 'routes' => ['Т02'] }
      stub_line(there, there.reverse)
      stub_all_stops(tram)
      get '/route/T30'
      expect(ties.call).to eq(0)

      stub_all_stops(tram, { 'code' => 9001, 'eng_name' => '', 'location' => [49.80, 24.0], 'routes' => ['Т22'] },
                     { 'code' => 9002, 'eng_name' => '', 'location' => [49.81, 24.0], 'routes' => ['Т22'] })
      get '/route/T30'
      expect(ties.call).to eq(1)
    end

    it 'joins neighbouring stops with the same transfers, and only those' do
      tram = ->(code, lat, *routes) { { 'code' => code, 'eng_name' => '', 'location' => [lat, 24.0], 'routes' => routes } }
      stub_line(there, there.reverse)
      stub_all_stops(tram.(1, 49.80, 'Т02'), tram.(2, 49.81, 'Т02'), tram.(3, 49.82, 'Т02', 'Т09'))
      get '/route/T30'
      expect(last_response.body.scan(icon('t2')).length).to eq(1)
      expect(last_response.body.scan(icon('t9')).length).to eq(1)
      expect(last_response.body.scan('class="tie"').length).to eq(2)
    end

    it 'shortens a long name in both languages' do
      there[1]['name'] = 'Лікувально-діагностичний центр "Сихів"'
      stub_all_stops({ 'code' => 9002, 'eng_name' => 'Likuvalno-diahnostychnyi tsentr "Sykhiv"', 'location' => [49.81, 24.0], 'routes' => ['Т30'] })
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).to include('>ЛДЦ &quot;Сихів&quot;<', '>Sykhiv Diagnostic Centre<')
    end

    it 'names a bus station at the nearest stop within a walk, and no other' do
      # Bus station 6 is about 260 m from the last stop and 1 km from the one before.
      there[1]['loc'] = [49.8361, 24.0580]
      there[2]['loc'] = [49.835491, 24.068231]
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body.scan('>Автостанція №6<').length).to eq(1)
      expect(last_response.body).to include('>Bus station #6<', icon('ico-bus-station'))
      expect(last_response.body.scan(icon('ico-bus-station')).length).to eq(1)
    end

    it 'names a train station in both languages' do
      there[1]['rail_station'] = { 'name' => 'Персенківка', 'distance' => 255 }
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).to include('>Персенківка<', '>Persenkivka<')
    end

    it 'names a station that shares its name with the stop' do
      there[1].merge!('name' => 'Зубрівська', 'rail_station' => { 'name' => 'Зубрівська', 'distance' => 100 })
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body.scan('>Зубрівська</text>').length).to eq(2)
    end

    it 'breaks a long station name in two where stops stand close' do
      close = (0...24).map { |i| line_stop(9100 + i, "Зупинка #{i}.", 49.70 + i * 0.005) }
      close[4]['rail_station'] = { 'name' => 'Львів-Головний', 'distance' => 100 }
      close[5]['rail_station'] = { 'name' => 'Львів-Приміський', 'distance' => 100 }
      stub_line(close, close.reverse)
      get '/route/T30'
      expect(last_response.body.scan('>Львів-</text>').length).to eq(2)
      expect(last_response.body).to include('>Головний</text>', '>Приміський</text>')
    end

    it 'keeps the badges of lanes that share the same two stops clear of each other' do
      names = (22..25).map { |n| "Т#{n}" }
      stub_all_stops(*[49.80, 49.81].each_with_index.map { |lat, i| { 'code' => 9001 + i, 'eng_name' => '', 'location' => [lat, 24.0], 'routes' => names } })
      stub_request(:get, "#{API_BASE}/routes.json").to_return(status: 200, body: names.map { |n|
        { 'short_name' => n.sub('Т', 'Тр'), 'type' => 'trolleybus', 'color' => '#3E9B7D' }
      }.to_json)
      # Stops far apart, and as close as they get.
      close = (0...26).map { |i| line_stop(9001 + i, "Зупинка #{i}.", 49.80 + i * 0.01) }
      [there, close].each do |line|
        stub_line(line, line.reverse)
        get '/route/T30'
        boxes = (22..25).map do |n|
          last_response.body[/<image xlink:href="#{Regexp.escape(icon("t#{n}"))}" ([^>]*)>/, 1].scan(/"([-\d.]+)"/).flatten.map(&:to_f)
        end
        boxes.combination(2) do |(x, y, size), (x2, y2, size2)|
          expect(x + size <= x2 + 0.1 || x2 + size2 <= x + 0.1 || y + size <= y2 + 0.1 || y2 + size2 <= y + 0.1).to be(true), "overlap: #{boxes}"
        end
        expect(boxes.map { |b| b[2] }.min).to be > 10
      end
    end

    it 'keeps station names readable where two stations share a stop beside a third' do
      close = (0...26).map { |i| line_stop(9100 + i, "Зупинка #{i}.", 49.8399 + i * 0.005) }
      close[0].merge!('loc' => [49.8399, 23.9951], 'rail_station' => { 'name' => 'Львів-Головний', 'distance' => 100 })
      close[1]['rail_station'] = { 'name' => 'Львів-Приміський', 'distance' => 100 }
      stub_line(close, close.reverse)
      get '/route/T30'
      sizes = last_response.body.scan(/scale\(([\d.]+)\)">(.*?)\n  <\/g>/m).flat_map do |scale, block|
        block.scan(/<text y="[\d.]+" font-size="([\d.]+)"/).map { |(size)| size.to_f * scale.to_f }
      end
      expect(sizes.length).to be >= 8
      expect(sizes.min).to be >= 3.9
    end

    it 'draws the Town Hall tower under Rynok Square, not under another market' do
      there[1]['name'] = 'Площа Старий Ринок'
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).not_to include('class="tower"')

      there[1]['name'] = 'Площа Ринок'
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body.scan('class="tower"').length).to eq(1)
    end

    it "credits the city service centre and the designer of the city's plates" do
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body.scan(icon('plate-credits')).length).to eq(1)
      expect(last_response.body).to include('© Єгор Каліберда, 2025')
    end

    it 'moves the credits aside when transfers stand in their place' do
      stub_line(there, there.reverse)
      place = -> { last_response.body[/class="credits" transform="translate\(([\d.]+)/, 1].to_f }
      get '/route/T30'
      expect(place.call).to eq(585.5)

      stub_all_stops({ 'code' => 1, 'eng_name' => '', 'location' => [49.82, 24.0], 'routes' => %w[Т02 Т09 Т22] })
      get '/route/T30'
      expect(place.call).to be < 585.5
    end

    it 'marks a stop served one way only with an arrow' do
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).not_to include('class="way"')

      stub_line(there, [there[2], line_stop(9004, 'Інша', 49.81), there[0]])
      get '/route/T30'
      expect(last_response.body.scan('class="way"').length).to eq(2)
      expect(last_response.body).to include('>Середина<', '>Інша<')
    end

    it "marks which way a lane's route goes at such a stop, from that route's own stops" do
      stub_all_stops({ 'code' => 9002, 'name' => 'Середина', 'eng_name' => '', 'location' => [49.81, 24.0], 'routes' => %w[Т30 Т22] })
      stub_request(:get, "#{API_BASE}/routes.json").to_return(status: 200, body: [
        { 'short_name' => 'Тр22', 'type' => 'trolleybus', 'color' => '#3E9B7D', 'external_id' => '22' },
        { 'short_name' => 'Тр30', 'type' => 'trolleybus', 'color' => '#EF88AA', 'external_id' => '30' }
      ].to_json)
      lane_route = stub_request(:get, "#{API_BASE}/routes/static/22").to_return(status: 200, body: { 'stops' => [there, []] }.to_json)
      stub_line(there, [there[2], there[0]])
      get '/route/T30'
      expect(last_response.body.scan(/class="lane-way"[^>]*fill="#3E9B7D"/).length).to eq(1)

      # Without its stops the plate would lack the arrow for as long as it is cached.
      remove_request_stub(lane_route)
      stub_request(:get, "#{API_BASE}/routes/static/22").to_return(status: 500)
      get '/route/T30'
      expect(last_response.status).to eq(503)
    end

    it 'draws a route whose ways start at different stops, and one with no way back' do
      stub_line(there, [there[2], there[1], line_stop(9004, 'Інша', 49.80)])
      get '/route/T30'
      expect(last_response.status).to eq(200)
      expect(last_response.body).to include('>Початок<', '>Інша<')

      stub_line(there, [])
      get '/route/T30'
      expect(last_response.status).to eq(200)
    end

    it 'escapes what the API sends' do
      there[1]['name'] = 'A & <b>'
      stub_line(there, there.reverse)
      get '/route/T30'
      expect(last_response.body).to include('A &amp; &lt;b&gt;')
    end

    it 'returns an uncached 404 for an unknown route and one without stops' do
      stub_line([], [], status: 404)
      get '/route/T30'
      expect(last_response.status).to eq(404)
      expect(last_response.headers['Cache-Control']).to include('no-store')

      stub_line([], [])
      get '/route/T30'
      expect(last_response.status).to eq(404)
    end

    %w[stops routes].each do |list|
      it "returns 503 rather than cache a plate without the #{list} list" do
        stub_line(there, there.reverse)
        stub_request(:get, "#{API_BASE}/#{list}.json").to_return(status: 500)
        get '/route/T30'
        expect(last_response.status).to eq(503)
        expect(last_response.headers['Cache-Control']).to include('no-store')
      end
    end
  end
end
