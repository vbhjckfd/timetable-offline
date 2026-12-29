require 'spec_helper'

RSpec.describe '#detect_layout' do
  it 'returns 3 for one type with 1 route' do
    expect(detect_layout(bus: %w[r1])).to eq(3)
  end

  it 'returns 3 for one type with 3 routes' do
    expect(detect_layout(tram: %w[r1 r2 r3])).to eq(3)
  end

  it 'returns 8 for one type with 4 routes' do
    expect(detect_layout(bus: %w[r1 r2 r3 r4])).to eq(8)
  end

  it 'returns 8 for 5 to 8 routes of one type, which wrap onto the second row' do
    expect(detect_layout(tram: %w[r1 r2 r3 r4 r5])).to eq(8)
    expect(detect_layout(bus: %w[r1 r2 r3 r4 r5 r6 r7 r8])).to eq(8)
  end

  it 'returns 28 for 5 buses with a night route, which needs the second row' do
    expect(detect_layout(bus: %w[r1 r2 r3 r4 r5], night: %w[r6])).to eq(28)
  end

  it 'returns 8 for two types each with ≤4 routes and ≤8 total' do
    expect(detect_layout(tram: %w[r1 r2 r3], bus: %w[r4 r5])).to eq(8)
  end

  it 'returns 8 for two types each with exactly 4 routes' do
    expect(detect_layout(tram: %w[r1 r2 r3 r4], bus: %w[r5 r6 r7 r8])).to eq(8)
  end

  it 'returns 28 for three types' do
    expect(detect_layout(bus: %w[r1], tram: %w[r2], trol: %w[r3])).to eq(28)
  end

  it 'returns 28 when one type exceeds 4 routes in a two-type set' do
    expect(detect_layout(bus: %w[r1 r2 r3 r4 r5], tram: %w[r6])).to eq(28)
  end

  it 'returns 28 when total routes exceed 8' do
    expect(detect_layout(bus: Array.new(9) { |i| "r#{i}" })).to eq(28)
  end
end

RSpec.describe '#get_transfers' do
  def make_transfer(route:, vehicle_type:, end_stop_code: 99)
    { 'route' => route, 'vehicle_type' => vehicle_type, 'end_stop_code' => end_stop_code }
  end

  def call(transfers_array)
    get_transfers('transfers' => transfers_array)
  end

  describe 'type categorisation' do
    it 'puts tram routes under :tram' do
      result = call([make_transfer(route: '14', vehicle_type: 'tram')])
      expect(result).to have_key(:tram)
      expect(result[:tram].first['route']).to eq('14')
    end

    it 'puts bus routes under :bus' do
      result = call([make_transfer(route: '25а', vehicle_type: 'bus')])
      expect(result).to have_key(:bus)
    end

    it 'puts trolleybus routes under :trol' do
      result = call([make_transfer(route: '3', vehicle_type: 'trol')])
      expect(result).to have_key(:trol)
    end

    it 'puts routes with the API "trolleybus" type under :trol' do
      result = call([make_transfer(route: 'Т25', vehicle_type: 'trolleybus')])
      expect(result).to have_key(:trol)
      expect(result[:trol].first['route']).to eq('Т25')
    end

    it 'falls back to :bus for an unknown vehicle_type instead of raising' do
      result = call([make_transfer(route: '99', vehicle_type: 'hovercraft')])
      expect(result).to have_key(:bus)
      expect(result[:bus].first['route']).to eq('99')
    end

    it 'puts routes starting with Н under :night regardless of vehicle_type' do
      result = call([make_transfer(route: 'Н1', vehicle_type: 'bus')])
      expect(result).to have_key(:night)
      expect(result[:night].first['route']).to eq('Н1')
    end

    it 'omits empty type keys' do
      result = call([make_transfer(route: '14', vehicle_type: 'tram')])
      expect(result.keys).to eq([:tram])
    end
  end

  describe 'route name normalisation' do
    def normalized(route, vehicle_type: 'bus')
      result = call([make_transfer(route: route, vehicle_type: vehicle_type)])
      result.values.flatten.first['route_normalized']
    end

    it 'lowercases the route name' do
      expect(normalized('14')).to eq('14')
    end

    it 'replaces Cyrillic а with Latin a' do
      expect(normalized('25а')).to eq('25a')
    end

    it 'replaces Cyrillic т with Latin t' do
      expect(normalized('3т', vehicle_type: 'bus')).to eq('3t')
    end

    it 'strips leading Cyrillic А (becomes leading Latin a, then dropped)' do
      expect(normalized('А36')).to eq('36a')
    end

    it 'appends "a" suffix to single-digit tram codes 1-6' do
      %w[1 2 3 4 5 6].each do |code|
        expect(normalized(code, vehicle_type: 'tram')).to eq("#{code}a")
      end
    end

    it 'appends "a" suffix to route 36' do
      expect(normalized('36')).to eq('36a')
    end

    it 'appends "a" suffix to route 47' do
      expect(normalized('47')).to eq('47a')
    end

    it 'does not append suffix to route 32' do
      expect(normalized('32')).to eq('32')
    end

    it 'collapses suffix а0 to a (e.g. 25а0 → 25a)' do
      expect(normalized('25а0')).to eq('25a')
    end

    it 'collapses t0 to t' do
      expect(normalized('т0', vehicle_type: 'tram')).to eq('t')
    end

    it 'normalises the airport route' do
      expect(normalized('Аеропорт')).to eq('airport')
    end
  end

  describe 'English stop name lookup' do
    it 'sets eng_end_stop_name from ENG_NAMES when code is known' do
      result = call([make_transfer(route: '3', vehicle_type: 'tram', end_stop_code: 2)])
      expect(result[:tram].first['eng_end_stop_name']).to eq('Staryi Rynok square')
    end

    it 'sets eng_end_stop_name to empty string for unknown end_stop_code' do
      result = call([make_transfer(route: '3', vehicle_type: 'tram', end_stop_code: 999999)])
      expect(result[:tram].first['eng_end_stop_name']).to eq('')
    end
  end
end

RSpec.describe '#apply_route_overrides' do
  def data(*routes)
    { 'transfers' => routes.map { |r| { 'route' => r, 'vehicle_type' => 'bus', 'end_stop_code' => 2 } } }
  end

  def routes(result)
    result['transfers'].map { |t| t['route'] }
  end

  describe 'remove' do
    it 'drops a route matched by its Latin query name' do
      result = apply_route_overrides(data('А47', 'А46'), remove: 'A47')
      expect(routes(result)).to eq(['А46'])
    end

    it 'drops several comma-separated routes' do
      result = apply_route_overrides(data('А47', 'А46', 'Т03'), remove: 'A47,T03')
      expect(routes(result)).to eq(['А46'])
    end

    it 'ignores surrounding whitespace' do
      result = apply_route_overrides(data('А47', 'А46'), remove: ' A47 , A46 ')
      expect(routes(result)).to be_empty
    end

    it 'ignores a route that does not serve the stop' do
      result = apply_route_overrides(data('А46'), remove: 'A99')
      expect(routes(result)).to eq(['А46'])
    end

    it 'leaves the list untouched when the param is absent' do
      result = apply_route_overrides(data('А46'))
      expect(routes(result)).to eq(['А46'])
    end
  end

  describe 'add' do
    it 'appends a route the API does not list' do
      result = apply_route_overrides(data('А46'), add: 'A47')
      expect(routes(result)).to eq(['А46', 'A47'])
    end

    it 'appends several comma-separated routes' do
      result = apply_route_overrides(data('А46'), add: 'A47,T02')
      expect(routes(result)).to eq(['А46', 'A47', 'T02'])
    end

    it 'does not duplicate a route the stop already has' do
      result = apply_route_overrides(data('А46'), add: 'A46')
      expect(routes(result)).to eq(['А46'])
    end

    it 'does not duplicate a route added twice in one param' do
      result = apply_route_overrides(data, add: 'A47,А47')
      expect(routes(result)).to eq(['A47'])
    end

    it 'infers trolleybus from a T prefix' do
      result = apply_route_overrides(data, add: 'T02')
      expect(result['transfers'].first['vehicle_type']).to eq('trol')
    end

    it 'infers bus from an A prefix' do
      result = apply_route_overrides(data, add: 'A47')
      expect(result['transfers'].first['vehicle_type']).to eq('bus')
    end

    it 'infers tram from a bare number' do
      result = apply_route_overrides(data, add: '8')
      expect(result['transfers'].first['vehicle_type']).to eq('tram')
    end

    it 'buckets an N-prefixed route as night' do
      result = apply_route_overrides(data, add: 'N1')
      expect(get_transfers(result)).to have_key(:night)
    end

    it 'gives the added route a blank destination' do
      transfer = apply_route_overrides(data, add: 'A47')['transfers'].first
      expect(transfer['end_stop_name']).to eq('')
      expect(get_transfers('transfers' => [transfer])[:bus].first['eng_end_stop_name']).to eq('')
    end

    # route_normalized lands in an xlink:href, so a name that is not a plain
    # badge must never reach the template.
    it 'rejects a token that would escape the icon path' do
      result = apply_route_overrides(data, add: '../../etc/passwd')
      expect(routes(result)).to be_empty
    end

    it 'rejects a token with punctuation' do
      result = apply_route_overrides(data, add: '47"/><script>')
      expect(routes(result)).to be_empty
    end
  end

  describe 'only' do
    it 'drops the routes it does not name' do
      result = apply_route_overrides(data('А47', 'А46', 'Т03'), only: 'A46,T03')
      expect(routes(result)).to eq(['А46', 'Т03'])
    end

    it 'lists the routes in the order written, not the upstream order' do
      result = apply_route_overrides(data('А47', 'А46'), only: 'A46,A47')
      expect(routes(result)).to eq(['А46', 'А47'])
    end

    it 'adds a listed route that does not serve the stop' do
      result = apply_route_overrides(data('А46'), only: 'A46,T03')
      expect(routes(result)).to eq(['А46', 'T03'])
    end

    it 'keeps the upstream entry for a route the API does list' do
      result = apply_route_overrides(data('А46'), only: 'A46')
      expect(result['transfers'].first['end_stop_code']).to eq(2)
    end

    it 'builds a route the API does not list from its name' do
      result = apply_route_overrides(data('А46'), only: 'T03')
      expect(result['transfers'].first['vehicle_type']).to eq('trol')
      expect(result['transfers'].first['end_stop_name']).to eq('')
    end

    it 'replaces the whole list when nothing it names is upstream' do
      result = apply_route_overrides(data('А46'), only: 'T03')
      expect(routes(result)).to eq(['T03'])
    end

    it 'does not list a route named twice' do
      result = apply_route_overrides(data('А46'), only: 'A46,А46')
      expect(routes(result)).to eq(['А46'])
    end

    it 'drops a name that is not a plain badge' do
      result = apply_route_overrides(data('А46'), only: 'A46,../../etc/passwd')
      expect(routes(result)).to eq(['А46'])
    end

    it 'leaves the list untouched when the param is absent' do
      result = apply_route_overrides(data('А46', 'А47'))
      expect(routes(result)).to eq(['А46', 'А47'])
    end

    it 'leaves the list untouched when the param is blank' do
      result = apply_route_overrides(data('А46', 'А47'), only: ' , ')
      expect(routes(result)).to eq(['А46', 'А47'])
    end
  end

  describe 'params together' do
    it 'removes first, so a route can be swapped for itself' do
      result = apply_route_overrides(data('А47'), add: 'A47', remove: 'A47')
      expect(routes(result)).to eq(['A47'])
    end

    it 'applies add and remove' do
      result = apply_route_overrides(data('А46', 'Т03'), add: 'T02', remove: 'T03')
      expect(routes(result)).to eq(['А46', 'T02'])
    end

    it 'appends an added route the only list does not name' do
      result = apply_route_overrides(data('А46', 'А47'), only: 'A46', add: 'T02')
      expect(routes(result)).to eq(['А46', 'T02'])
    end

    it 'does not append an added route the only list already names' do
      result = apply_route_overrides(data('А46'), only: 'A46,T02', add: 'T02')
      expect(routes(result)).to eq(['А46', 'T02'])
    end

    it 'lets remove cut into the only list' do
      result = apply_route_overrides(data('А46', 'А47', 'Т03'), only: 'A46,A47', remove: 'A47')
      expect(routes(result)).to eq(['А46'])
    end
  end
end

RSpec.describe '#directions_layout' do
  def routes(n) = Array.new(n) { |i| "r#{i}" }

  it 'stacks tram, trolleybus and bus sections one after another' do
    layout = directions_layout(bus: routes(1), tram: routes(2), trol: routes(3))
    expect(layout[:sections].keys).to eq(%i[tram trol bus])
    expect(layout[:sections][:tram]).to eq(873.0)
    expect(layout[:sections][:trol]).to be_within(0.01).of(873 + 325.41 + 2 * 119.87)
    expect(layout[:sections][:bus]).to be_within(0.01).of(layout[:sections][:trol] + 325.41 + 3 * 119.87)
  end

  it 'starts the first section at the top whatever its type' do
    expect(directions_layout(bus: routes(3))[:sections]).to eq(bus: 873.0)
  end

  it 'keeps a column that fits at full size' do
    expect(directions_layout(bus: routes(14), tram: routes(2))[:scale]).to eq(1.0)
  end

  it 'scales a column that would run into the legend so its last row ends above it' do
    layout = directions_layout(bus: routes(22), tram: routes(2))
    expect(layout[:scale]).to be < 1.0
    bottom = layout[:sections][:bus] + DIRECTIONS_SECTION_TAIL + 22 * DIRECTIONS_ROW
    expect(DIRECTIONS_TOP + (bottom - DIRECTIONS_TOP) * layout[:scale]).to be_within(0.01).of(DIRECTIONS_BOTTOM)
  end
end

RSpec.describe '#faded_route_colours' do
  def stop(*routes) = routes.map { |r, type| { 'route' => r, 'vehicle_type' => type } }

  it 'reads every tram and trolleybus line on the drawing' do
    expect(ROUTE_INK.values.uniq.sort).to eq([1, 2, 3, 4, 6, 7, 8, 9, 22, 23, 24, 25, 27, 29, 30, 31, 32, 33, 38])
  end

  it 'fades every line but the stop\'s own' do
    faded = faded_route_colours(stop(['6', 'tram'], ['Т23', 'trolleybus'], ['А20', 'bus']))
    expect(faded.map { |c| ROUTE_INK[c] }).not_to include(6, 23)
    expect(faded).to include('#0c67b1', '#0f5c1c')
    expect(faded).not_to include('#bd805c', '#ba7f5e')
  end

  it 'fades nothing at a stop with no line on the drawing' do
    expect(faded_route_colours(stop(['А20', 'bus'], ['14', 'tram']))).to be_empty
  end

  it 'fades the digits of an end badge with it' do
    css = faded_routes_css(stop(['6', 'tram']))
    expect(css).to include('#scheme-numbers-bold [fill="#e8e348"] + [fill="#1a1a18"] + [fill="#1a1a18"]')
    expect(css).not_to include('"#933d90"')
  end

  it 'gives no CSS when nothing fades' do
    expect(faded_routes_css(stop(['А20', 'bus']))).to be_nil
  end
end

RSpec.describe '#parallel_lanes' do
  def t(route, type = 'tram') = { 'route' => route, 'vehicle_type' => type, 'color' => "##{route}" }

  let(:route) { t('Т03') }

  it 'gives each same-kind route its unbroken runs, longest-running innermost' do
    rows = [[t('Т08')], [t('Т08'), t('Т09')], [t('Т08'), t('Т09')], [t('Т09')], [t('Т04'), t('Т09')], [], []]
    lanes = parallel_lanes(route, rows)
    expect(lanes.map { |l| [l[:route]['route'], l[:runs]] })
      .to eq([['Т09', [[1, 4]]], ['Т04', [[4, 4]]], ['Т08', [[0, 2]]]])
  end

  it 'splits a route that leaves and rejoins into two runs' do
    lanes = parallel_lanes(route, [[t('Т09')], [], [t('Т09')]])
    expect(lanes.first[:runs]).to eq([[0, 0], [2, 2]])
  end

  it 'leaves out buses, other kinds and the route itself' do
    rows = [[t('А07', 'bus'), t('Т25', 'trolleybus'), t('Т03')]]
    expect(parallel_lanes(route, rows)).to eq([])
  end

  it 'draws trams and trolleybuses running beside a bus, never other buses' do
    lanes = parallel_lanes(t('А07', 'bus'), [[t('А20', 'bus'), t('Т25', 'trolleybus'), t('Т09')], [t('Т25', 'trolleybus')]])
    expect(lanes.map { |l| [l[:route]['route'], l[:runs]] }).to eq([['Т25', [[0, 1]]]])
  end

  it 'leaves a route that only crosses a bus at one stop to the interchanges' do
    lanes = parallel_lanes(t('А07', 'bus'), [[t('Т09')], [t('Т25', 'trolleybus')], [t('Т25', 'trolleybus')], [t('Т09')]])
    expect(lanes.map { |l| [l[:route]['route'], l[:runs]] }).to eq([['Т25', [[1, 2]]]])
  end
end

RSpec.describe '#other_electric' do
  def t(route, type) = { 'route' => route, 'vehicle_type' => type }

  it 'keeps only the other electric kind, never buses' do
    groups = other_electric(t('Т03', 'tram'), [t('Т25', 'trolleybus'), t('Т09', 'tram'), t('А07', 'bus'), t('Т11', 'trolleybus')])
    expect(groups.transform_values { |ts| ts.map { |x| x['route'] } }).to eq(trol: %w[Т11 Т25])
  end

  it 'gives a bus both trams and trolleybuses' do
    groups = other_electric(t('А07', 'bus'), [t('Т25', 'trolleybus'), t('Т09', 'tram'), t('А20', 'bus')])
    expect(groups.keys).to eq(%i[tram trol])
  end

  it 'leaves out routes already drawn as lanes at the stop' do
    groups = other_electric(t('А07', 'bus'), [t('Т25', 'trolleybus'), t('Т09', 'tram')], %w[Т25])
    expect(groups.keys).to eq(%i[tram])
  end
end

RSpec.describe '#schedule_for' do
  def stop(code, transfers = []) = { 'code' => code, 'name' => "S#{code}", 'loc' => [49.8 + code / 1000.0, 24.0], 'transfers' => transfers }

  let(:tram) { { 'route' => 'Т09', 'vehicle_type' => 'tram' } }

  def sheet_for(count, transfers = ->(_) { [] })
    first = stop(0).merge('schedule' => { 'workday' => %w[06:13] })
    route = { 'stops' => [[first, *(1..count).map { |c| stop(c, transfers.(c)) }]] }
    schedule_for(0, { 'direction_id' => 0 }, route)
  end

  it 'lists every stop ahead when they fit' do
    expect(sheet_for(15)[:next_stops].map { |s| s['code'] }).to eq((1..15).to_a)
  end

  it 'cuts a longer line in the middle, keeping its first and last stops around a gap' do
    rows = sheet_for(40)[:next_stops]
    expect(rows.length).to eq(15)
    expect(rows.map { |s| s['code'] }).to eq([*1..7, nil, *34..40])
    expect(rows[7]).to include('gap' => true)
  end

  def routes(n) = (1..n).map { |i| { 'route' => "Т#{i}", 'vehicle_type' => 'tram' } }

  it 'builds an island around the stop with the most interchanges and its two neighbours' do
    rows = sheet_for(40, ->(c) { { 19 => routes(1), 20 => routes(3), 22 => routes(2) }.fetch(c, []) })[:next_stops]
    expect(rows.map { |s| s['code'] }).to eq([1, 2, 3, nil, 19, 20, 21, nil, 38, 39, 40])
    expect(rows.values_at(3, 7)).to all(include('gap' => true))
  end

  it 'counts only tram and trolleybus interchanges, which the sheet draws, when placing the island' do
    buses = (1..9).map { |i| { 'route' => "А#{i}", 'vehicle_type' => 'bus' } }
    rows = sheet_for(40, ->(c) { { 20 => [tram], 30 => buses }.fetch(c, []) })[:next_stops]
    expect(rows.map { |s| s['code'] }).to eq([1, 2, 3, nil, 19, 20, 21, nil, 38, 39, 40])
  end

  it 'builds two islands when two stops share the most interchanges' do
    rows = sheet_for(40, ->(c) { [12, 28].include?(c) ? routes(2) : [] })[:next_stops]
    expect(rows.map { |s| s['code'] }).to eq([1, 2, 3, nil, 11, 12, 13, nil, 27, 28, 29, nil, 38, 39, 40])
  end

  it 'picks tied stops whose neighbours hold the most interchanges, a gap apart' do
    rows = sheet_for(40, ->(c) { c.between?(15, 25) ? [tram] : [] })[:next_stops]
    expect(rows.map { |s| s['code'] }).to eq([1, 2, 3, nil, 15, 16, 17, nil, 19, 20, 21, nil, 38, 39, 40])
  end

  it 'keeps the single middle cut when the ends hold as many interchanges' do
    rows = sheet_for(40, ->(c) { c <= 7 || c >= 34 ? [tram] : [] })[:next_stops]
    expect(rows.map { |s| s['code'] }).to eq([*1..7, nil, *34..40])
  end

  it 'carries a lane across the gap only when it runs on both sides' do
    rows = sheet_for(40, ->(c) { c.between?(5, 36) ? [tram] : [] })[:next_stops]
    expect(rows[7]['transfers']).to eq([tram])
    rows = sheet_for(40, ->(c) { c <= 7 ? [tram] : [] })[:next_stops]
    expect(rows[7]['transfers']).to eq([])
  end
end

RSpec.describe '#short_name' do
  it 'shortens a long stop name for the sheet, Ukrainian or English' do
    expect(short_name('Лікувально-діагностичний центр "Сихів"')).to eq('ЛДЦ "Сихів"')
    expect(short_name('Shevchenkivskyi district administration')).to eq('Shevchenkivskyi district admin.')
  end

  it 'leaves other names as they are' do
    expect(short_name('Шухевича')).to eq('Шухевича')
  end
end

RSpec.describe '#fixed_stop_name' do
  it "corrects the API's typos and village separators" do
    expect(fixed_stop_name('Ребілітаційний центр Незламні')).to eq('Реабілітаційний центр Незламні')
    expect(fixed_stop_name('Лисиничі.Героїв Крут')).to eq('Лисиничі, Героїв Крут')
  end

  it 'gives the poles of one stop one name' do
    expect(fixed_stop_name('Автостанція № 6')).to eq('Автостанція №6')
    expect(fixed_stop_name("Станція п'ятий парк")).to eq("Станція П'ятий парк")
    expect(fixed_stop_name('Котика')).to eq('Богдана Котика')
    expect(fixed_stop_name('Великі Грибовичі')).to eq('Великі Грибовичі, Садова')
    expect(fixed_stop_name('Коновальця')).to eq('Коновальця, музей Труша')
  end

  it 'leaves other names as they are' do
    expect(fixed_stop_name('Шухевича')).to eq('Шухевича')
  end
end

RSpec.describe '#eng_name_for' do
  it 'corrects typos and gives one stop one English name' do
    { '“5th park“ railvay station' => '5th Park railway station', "Epi\u0441entr" => 'Epicentr',
      'Lem square' => 'Lem Square', 'Lema Square' => 'Lem Square',
      'Ploshcha Kropyvnytskoho' => 'Kropyvnytskoho square', 'Railway station' => 'Main Railway station',
      'Lviv Polytechnic University' => 'Lviv Polytechnic', 'Franko Museum' => 'Ivan Franko Museum',
      'Vil’khova' => 'Vilkhova', 'Kovel’s’ka' => 'Kovelska', 'Kovel’ska' => 'Kovelska',
      'Rus’ka' => 'Ruska', 'Videns’ka' => 'Videnska', 'Bal’zaka' => 'Balzaka',
      'Bilohorshcha uban forest' => 'Bilohorshcha urban forest', 'Pidbirtsi, Zaliznyczna' => 'Pidbirtsi, Zaliznychna',
      'Dublyany, school' => 'Dublyany, School',
      'Volia- Homuletska, Centre' => 'Volia Hamuletska, Centre' }.each do |sent, name|
      expect(eng_name_for(0, sent)).to eq(name)
    end
  end

  it 'gives a pole sent under the name of another stop its own' do
    expect(eng_name_for(405, 'Kolomyiska-Tryliovskoho')).to eq('Tryliovskoho')
    expect(eng_name_for(410, 'Kolomyiska-Tryliovskoho')).to eq('Kolomyiska-Tryliovskoho')
  end
end

RSpec.describe '#key_columns' do
  # A line of stops both ways make, then the given ends; busy stops are the ones it would pick.
  def kept(head, tail)
    middle = (0...30).map { |i| { name: "S#{i}", way: :both, routes: 1 } }
    ends = [head, tail].map { |stops| stops.map { |name, way| { name: name, way: way, routes: 9 } } }
    key_columns(ends[0] + middle + ends[1]).map { |c| [c[:name], c[:way]] }
  end

  it 'keeps a stop the line passes twice once' do
    names = kept([['A', :both], ['Park', :out], ['A', :out]], [['Z', :both]]).map(&:first)
    expect(names.count('A')).to eq(1)
  end

  it 'ends at the stop served both ways, not where the turning loop comes back to it' do
    expect(kept([['A', :both]], [['Z', :both], ['Loop', :out], ['Z', :out]]).last).to eq(['Z', :both])
    expect(kept([['A', :back], ['Loop', :back], ['A', :both]], [['Z', :both]]).first).to eq(['A', :both])
    expect(kept([['A', :both]], [['Y', :both], ['Z', :out]]).last).to eq(['Z', :out])
  end
end

RSpec.describe '#line_columns' do
  def stops(*names) = names.map { |n| { 'name' => n } }

  # The way back is given as the API lists it: from the far end home.
  def columns(out, back) = line_columns([stops(*out), stops(*back)]).map { |c| [c[:name], c[:way]] }

  it 'gives a stop served both ways one column' do
    expect(columns(%w[A B C], %w[C B A])).to eq([['A', :both], ['B', :both], ['C', :both]])
  end

  it 'marks a stop served one way only' do
    expect(columns(%w[A B C], %w[C A])).to eq([['A', :both], ['B', :out], ['C', :both]])
    expect(columns(%w[A C], %w[C B A])).to eq([['A', :both], ['B', :back], ['C', :both]])
  end

  it 'takes turns where the two ways use different stops' do
    expect(columns(%w[A P Q Z], %w[Z Y X A])).to eq(
      [['A', :both], ['P', :out], ['X', :back], ['Q', :out], ['Y', :back], ['Z', :both]]
    )
  end

  it 'lists a terminus with separate arrival and departure poles once, keeping both poles' do
    line = line_columns([stops('A', 'B', 'B'), stops('B', 'A')])
    expect(line.map { |c| c[:name] }).to eq(%w[A B])
    expect(line.last[:poles].length).to eq(3)
  end
end

RSpec.describe '#line_lanes' do
  def route(name, type) = { name: name, type: type, color: '#000000' }

  let(:t22) { route('t22', :trol) }
  let(:t27) { route('t27', :trol) }
  let(:tram) { route('t9', :tram) }

  # One array of transfers per stop; a stop in one_way is served one way only.
  def lanes(type, transfers, one_way: [])
    columns = transfers.each_with_index.map { |ts, i| { transfers: ts, way: one_way.include?(i) ? :out : :both } }
    line_lanes(columns, type).map { |l| [l[:route][:name], l[:stops], l[:slot]] }
  end

  it 'runs only the same kind beside a tram or trolleybus' do
    expect(lanes(:trol, [[t22], [t22, tram], []])).to eq([['t22', [0, 1], 0]])
  end

  it 'runs both electric kinds beside a bus, but not one that only crosses it' do
    expect(lanes(:bus, [[tram], [tram], [t22]])).to eq([['t9', [0, 1], 0]])
  end

  it 'breaks a lane at a stop both ways serve without it, but not at a one-way stop' do
    expect(lanes(:trol, [[], [t22], [], [t22], []])).to eq([['t22', [1], 0], ['t22', [3], 0]])
    expect(lanes(:trol, [[], [t22], [], [t22], []], one_way: [2])).to eq([['t22', [1, 3], 0]])
  end

  it 'breaks a lane on a key stops plate at a stop left out that both ways serve without it' do
    all = [[], [t22], [], [t22], [t22], [t22], []].map { |ts| { transfers: ts, way: :both } }
    lanes = line_lanes(all.values_at(0, 1, 3, 5, 6), :trol, all)
    expect(lanes.map { |l| l[:stops] }).to contain_exactly([1], [2, 3])
  end

  it 'has no lane for a route met only at the terminus' do
    expect(lanes(:trol, [[t22], [], [t27]])).to eq([])
  end

  it 'puts lanes that overlap or touch in different slots, the longest nearest the line' do
    expect(lanes(:trol, [[t27], [t22, t27], [t22], [t22]])).to eq([['t22', [1, 2, 3], 0], ['t27', [0, 1], 1]])
  end
end

# Around Ploshcha Franka, as trams 8, 3, 9 and 4 use it: two stops, one each way.
RSpec.describe 'the line around a pair of one-way stops' do
  def route(name, type) = { name: name, type: type, color: '#000000' }

  let(:t3) { route('t3', :tram) }
  let(:t9) { route('t9', :tram) }
  let(:t25) { route('t25', :trol) }
  let(:t24) { route('t24', :trol) }

  # met: { route => [metres, poles at this stop] }
  def column(name, way, met)
    met = met.transform_values { |metres, poles| { metres: metres, poles: poles } }
    { name: name, way: way, met: met, transfers: met.keys }
  end

  let(:columns) do
    [
      column('Соборна', :both, t3 => [0, [74]], t9 => [76, []]),
      column('Саксаганського', :both, t3 => [0, [36]], t9 => [0, [36]], t24 => [92, []], t25 => [92, []]),
      column('Площа Франка', :out, t3 => [52, [34, 31]], t9 => [52, [34, 31]], t25 => [58, []]),
      column('Стрийський ринок', :back, t3 => [118, []], t9 => [118, []], t25 => [33, [81]]),
      column('Стрийський парк', :both, {})
    ]
  end

  it 'runs a lane only where both use the same stop' do
    lanes = line_lanes(settle_lanes(columns, :tram), :tram)
    expect(lanes.to_h { |l| [l[:route][:name], l[:stops]] }).to eq('t3' => [0, 1, 2], 't9' => [1, 2])
    expect(columns[3][:transfers]).to eq([t25])
  end

  it 'offers a transfer once, where it is nearest, rather than at two blocks side by side' do
    lanes = line_lanes(settle_lanes(columns, :tram), :tram)
    blocks = line_blocks(columns, lanes).map { |b| [b[:stops], b[:routes].map { |r| r[:name] }] }
    expect(blocks).to eq([[[1], ['t24']], [[2, 3], ['t25']]])
  end

  it 'offers it at the stop served both ways, even if one served one way is nearer' do
    columns[2][:met].delete(t25)
    columns[2][:transfers].delete(t25)
    columns[2][:way] = :both
    columns[1][:way] = :out
    columns[0][:met][t24] = { metres: 140, poles: [] }
    columns[0][:transfers] << t24
    blocks = line_blocks(columns, line_lanes(settle_lanes(columns, :tram), :tram))
    expect(blocks.select { |b| b[:routes].include?(t24) }.map { |b| b[:stops] }).to eq([[0]])
  end

  it 'reads which way another route runs from its own order of stops' do
    stops = ->(*list) { list.map { |code, name| { 'code' => code, 'name' => name } } }
    along = [stops.([1, 'Соборна'], [361, 'Площа Франка'], [37, 'Стрийський парк'])]
    against = [stops.([28, 'Стрийський парк'], [361, 'Площа Франка'], [1, 'Соборна'])]
    expect(way_along(columns, 2, along, [361])).to eq(:out)
    expect(way_along(columns, 2, against, [361])).to eq(:back)
    expect(way_along(columns, 2, along + against, [361])).to eq(:both)
    expect(way_along(columns, 2, [stops.([361, 'Площа Франка'], [5, 'Деінде'])], [361])).to be_nil
  end
end
