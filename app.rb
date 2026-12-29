require 'sinatra/base'
require 'faraday'
require 'rqrcode'
require 'base64'
require 'erb'
require 'cgi'
require 'json'

require_relative './eng_names.rb'

ENG_NAMES_BY_CODE = ENG_NAMES.each_with_object({}) { |entry, h| h[entry[:code]] = entry[:eng_name] }.freeze

# NatGrotesk comes only as an SVG font, cut from the city's panel template. The
# panel embeds the OpenType font tools/natgrotesk_otf.py builds from it, which
# browsers render too, and measures names with the SVG font's glyph advances
# (per 1000 units of em) to centre and shrink them.
NATGROTESK_OTF = Base64.strict_encode64(File.binread(File.join(__dir__, 'public/fonts/NatGrotesk/NatGrotesk-Regular.otf'))).freeze
NATGROTESK_SVG = File.read(File.join(__dir__, 'public/fonts/NatGrotesk/NatGrotesk-Regular.svg'))
NATGROTESK_DEFAULT_ADVANCE = NATGROTESK_SVG[/<font\b[^>]*\shoriz-adv-x="([\d.]+)"/, 1].to_f
NATGROTESK_ADVANCES = NATGROTESK_SVG.scan(/<glyph unicode="([^"]*)" horiz-adv-x="([\d.]+)"/)
                                    .to_h { |glyph, advance| [CGI.unescapeHTML(glyph), advance.to_f] }.freeze

def natgrotesk_width(text, size)
  text.to_s.each_char.sum { |c| NATGROTESK_ADVANCES.fetch(c, NATGROTESK_DEFAULT_ADVANCE) } * size / 1000.0
end

# The schedule sheet is set in RoadUA, embedded as Regular and Bold. Names are
# measured with Regular's advances (per 1000 units of em), dumped from the OTF
# with fontTools into RoadUA-Regular.json.
ROADUA_DIR = File.join(__dir__, 'public/fonts/RoadUA')
ROADUA_REGULAR_OTF = Base64.strict_encode64(File.binread(File.join(ROADUA_DIR, 'RoadUA-Regular.otf'))).freeze
ROADUA_BOLD_OTF = Base64.strict_encode64(File.binread(File.join(ROADUA_DIR, 'RoadUA-Bold.otf'))).freeze
ROADUA_ADVANCES = JSON.parse(File.read(File.join(ROADUA_DIR, 'RoadUA-Regular.json'))).freeze

def roadua_width(text, size)
  text.to_s.each_char.sum { |c| ROADUA_ADVANCES.fetch(c, 500) } * size / 1000.0
end

# The line diagram is set in MyriadPro Regular, like the city's plates.
MYRIAD_REGULAR_OTF = Base64.strict_encode64(File.binread(File.join(__dir__, 'public/fonts/MyriadPro/MyriadPro-Regular.otf'))).freeze

# The sign's stop name is set in MyriadPro Semibold, measured the same way.
MYRIAD_ADVANCES = JSON.parse(File.read(File.join(__dir__, 'public/fonts/MyriadPro/MyriadPro-Semibold.json'))).freeze

def myriad_width(text, size)
  text.to_s.each_char.sum { |c| MYRIAD_ADVANCES.fetch(c, 600) } * size / 1000.0
end

# The API is the source of truth for English names: it covers more stops than
# eng_names.rb and is kept current (e.g. stop 27 is "Lem Square" upstream, still
# "Sakharova" in the table). The table is only a fallback for stops the API has
# no translation for, and stops in neither get an empty string rather than a 500.
def eng_name_for(code, api_name)
  name = api_name.to_s.strip.empty? ? (ENG_NAMES_BY_CODE[code.to_i] || '') : api_name
  # English labels spell numbers "#5", not the Cyrillic-style "№ 5" the API sends.
  name = name.gsub(/\s*№\s*/, ' #').strip
  ENG_NAME_FIXES[code.to_i] || ENG_NAME_FIXES.fetch(name, name)
end

# English names the API spells wrong or gives one stop's poles differently, by name or stop code.
ENG_NAME_FIXES = {
  '“5th park“ railvay station' => '5th Park railway station',
  "Epi\u0441entr" => 'Epicentr', # a Cyrillic "с"
  'Lem square' => 'Lem Square',
  'Lema Square' => 'Lem Square',
  'Ploshcha Kropyvnytskoho' => 'Kropyvnytskoho square',
  'Railway station' => 'Main Railway station',
  'Lviv Polytechnic University' => 'Lviv Polytechnic',
  'Franko Museum' => 'Ivan Franko Museum',
  'Vil’khova' => 'Vilkhova',
  'Kovel’s’ka' => 'Kovelska',
  'Kovel’ska' => 'Kovelska',
  'Rus’ka' => 'Ruska',
  'Videns’ka' => 'Videnska',
  'Bal’zaka' => 'Balzaka',
  'Bilohorshcha uban forest' => 'Bilohorshcha urban forest',
  'Pidbirtsi, Zaliznyczna' => 'Pidbirtsi, Zaliznychna',
  'Dublyany, school' => 'Dublyany, School',
  'Volia- Homuletska, Narodnyi Dim' => 'Volia Hamuletska, Narodnyi Dim',
  'Volia- Homuletska, Church' => 'Volia Hamuletska, Church',
  'Volia- Homuletska, Centre' => 'Volia Hamuletska, Centre',
  'Volia- Homuletska, Zelena' => 'Volia Hamuletska, Zelena',
  405 => 'Tryliovskoho' # by code: sent under the name of another stop, Kolomyiska-Tryliovskoho
}.freeze

# Stop names the API spells wrong: typos, a full stop for the comma after a village, and poles
# of one stop named differently, which would make it two stops on a line.
STOP_NAME_FIXES = {
  'Ребілітаційний центр Незламні' => 'Реабілітаційний центр Незламні',
  'Воля Гамулецька, Народний Дім' => 'Воля Гамулецька, Народний дім',
  'Брюховичі. Смолиста' => 'Брюховичі, Смолиста',
  'Брюховичі. Вокзал' => 'Брюховичі, Вокзал',
  'Винники. Козацька' => 'Винники, Козацька',
  'Винники. Франка' => 'Винники, Франка',
  'Лисиничі.Героїв Крут' => 'Лисиничі, Героїв Крут',
  'Автостанція № 6' => 'Автостанція №6',
  "Станція п'ятий парк" => "Станція П'ятий парк",
  'Котика' => 'Богдана Котика',
  'Коновальця' => 'Коновальця, музей Труша',
  'Великі Грибовичі' => 'Великі Грибовичі, Садова'
}.freeze

def fixed_stop_name(name)
  STOP_NAME_FIXES.fetch(name, name)
end

# A schedule sheet's stop list has room for about 500 px of name; these would shrink far
# past that, so the sheet prints them shorter (Ukrainian and English alike).
SHORT_NAMES = {
  'Лікувально-діагностичний центр "Виговського"' => 'ЛДЦ "Виговського"',
  'Лікувально-діагностичний центр "Левандівка"' => 'ЛДЦ "Левандівка"',
  'Лікувально-діагностичний центр "Сихів"' => 'ЛДЦ "Сихів"',
  'Лікувально-діагностичний центр Сихів' => 'ЛДЦ "Сихів"',
  'Коледж інформаційних технологій' => 'Коледж ІТ',
  'Залізничний вокзал Підзамче' => 'Вокзал Підзамче',
  'Католицький університет' => 'УКУ',
  'Академія сухопутних військ' => 'НАСВ',
  'Театр опери та балету' => 'Оперний театр',
  'Реабілітаційний центр Незламні' => 'Центр «Незламні»',
  'Рудно, Володимира Великого' => 'Рудно, В. Великого',
  'Дубляни, Землевпорядний факультет' => 'Дубляни, Землевпорядний ф-т',
  'Голосківський цвинтар, 36 поле' => 'Голосківський цв., 36 поле',
  'Музей народної архітектури' => 'Музей нар. архітектури',
  'Коледж харчових технологій' => 'Коледж харч. технологій',
  'Брюховичі, Пожежна частина' => 'Брюховичі, Пожежна ч.',
  'Коломийська - Трильовського' => 'Коломийська-Трильовського',
  'Likuvalno-diahnostychnyi tsentr "Vyhovskoho"' => 'Vyhovskoho Diagnostic Centre',
  'Likuvalno-diahnostychnyi tsentr "Levandivka"' => 'Levandivka Diagnostic Centre',
  'Likuvalno-diahnostychnyi tsentr "Sykhiv"' => 'Sykhiv Diagnostic Centre',
  'Likuvalno-diahnostychnyi tsentr Sykhiv' => 'Sykhiv Diagnostic Centre',
  'Avtostantsiia #4' => 'Bus station #4',
  'Avtostantsiia Zakhidna' => 'Zakhidna Bus station',
  'Koledzh informatsiinykh tekhnolohii' => 'IT College',
  'Rebilitatsiinyi tsentr Nezlamni' => 'Nezlamni Centre',
  'Shevchenkivskyi district administration' => 'Shevchenkivskyi district admin.',
  'Zaliznychnyi district administration' => 'Zaliznychnyi district admin.',
  'Sykhivskyi district administration' => 'Sykhivskyi district admin.',
  'Vynnyky, Ophthalmologic polyclinic' => 'Vynnyky, Eye clinic',
  'Hnat Khotkevych Palace of Culture' => 'Khotkevych Palace of Culture'
}.freeze

def short_name(name)
  SHORT_NAMES.fetch(name, name)
end

# The city's sign guide gives sizes in mm on a 500 mm wide plate, drawn 5906 px wide.
def sign_mm(length)
  length * 5906 / 500.0
end

# The stop name in a sign's top left corner, one line between the margins: a name too long
# for it is printed short if it has a short form, and shrunk if it still does not fit.
SIGN_NAME_SIZE = sign_mm(28)
SIGN_NAME_WIDTH = sign_mm(447)

def sign_name(name)
  name = short_name(name) if myriad_width(name, SIGN_NAME_SIZE) > SIGN_NAME_WIDTH
  width = [myriad_width(name, SIGN_NAME_SIZE), SIGN_NAME_WIDTH].max
  { text: name, size: SIGN_NAME_SIZE * SIGN_NAME_WIDTH / width }
end

def detect_layout(transfers)
  routeTypesCount = transfers.keys.length
  routesCount = transfers.values.flatten.length

  if (routeTypesCount == 1 && routesCount <= 3)
    n = 3
  elsif (routeTypesCount == 1 && routesCount <= 8)
    n = 8 # one type wraps onto the second row
  elsif (routeTypesCount == 2 && transfers.values.all? {|rs| rs.length <= 4 })
    n = 8
  else
    n = 28
  end
  n
end

VEHICLE_TYPES = {
  'bus' => :bus,
  'tram' => :tram,
  'trol' => :trol,
  'trolleybus' => :trol,
}.freeze

# Cyrillic route names map onto Latin icon filenames: А03 → a03 → a3 → 3 → 3a,
# Т25 → t25, Аеропорт → airport.
def normalize_route_name(route)
  name = route.to_s.downcase
  name = name.gsub(/[тан]/, 'т' => 't', 'а' => 'a', 'н' => 'n')
  name = name.gsub('a0', 'a')
  name = name.gsub('t0', 't')
  name = name.gsub('n0', 'n')
  name = name[1..-1] if name.chr == "a"
  name = 'airport' if name == "еропорt"
  name = name + "a" if ["1", "2", "3", "4", "5", "6", "36", "47"].include? name
  name
end

def get_transfers(data)
  transfers = {
    bus: [],
    tram: [],
    trol: [],
    night: [],
  }

  Array(data['transfers']).each do |t|
    name = normalize_route_name(t['route'])

    # Night routes are Н-prefixed whatever vehicle the API says runs them, and
    # the normalised name is where that prefix has become a Latin n.
    if name.start_with? 'n'
      type = :night
    else
      type = VEHICLE_TYPES.fetch(t['vehicle_type'], :bus)
    end

    t['route_normalized'] = name

    t['eng_end_stop_name'] = eng_name_for(t['end_stop_code'], t['end_stop_eng_name'])

    transfers[type] << t
  end

  transfers = transfers.delete_if { |k, v| v.empty? }
end

# The normalised name is also the icon filename, interpolated straight into an
# xlink:href, so anything that is not a plain badge name never gets that far.
ROUTE_TOKEN = /\A[a-z0-9]{1,8}\z/

# The API has no vehicle type for a route it does not know serves the stop, so
# it is read off the prefix: Т/T trolleybus, А/A bus, Н/N night, bare digits tram.
def infer_vehicle_type(route)
  case route.to_s.downcase.gsub(/[тан]/, 'т' => 't', 'а' => 'a', 'н' => 'n').chr
  when 't' then 'trol'
  when 'a', 'n' then 'bus'
  else 'tram'
  end
end

# A route the API does not list for the stop, built from its name alone. There
# is no destination to give it: the API only names end stops for routes it says
# serve the stop. nil for a name that is not a plain badge.
def synthesized_route(token)
  return nil unless normalize_route_name(token).match?(ROUTE_TOKEN)

  {
    'route' => token,
    'vehicle_type' => infer_vehicle_type(token),
    'end_stop_code' => nil,
    'end_stop_name' => '',
    'end_stop_eng_name' => '',
  }
end

# ?only=A46,T02&add=…&remove=… — hand-editing of the route list, for stops whose
# upstream data is behind reality. Applied in that order: only replaces the list
# outright, remove drops routes, add appends them. Every side matches on the
# normalised name, so "A47", Cyrillic "А47" and "47" all mean the same route.
#
# only is the whole list, in the order written: a name the API does list keeps
# its upstream data, a name it does not is built from the name alone.
def apply_route_overrides(data, only: nil, add: nil, remove: nil)
  transfers = Array(data['transfers'])

  kept = route_tokens(only).uniq { |token| normalize_route_name(token) }
  if kept.any?
    upstream = transfers.group_by { |t| normalize_route_name(t['route']) }
    transfers = kept.flat_map do |token|
      upstream[normalize_route_name(token)] || synthesized_route(token)
    end.compact
  end

  removed = route_tokens(remove).map { |token| normalize_route_name(token) }
  transfers = transfers.reject { |t| removed.include?(normalize_route_name(t['route'])) }

  present = transfers.map { |t| normalize_route_name(t['route']) }

  route_tokens(add).each do |token|
    name = normalize_route_name(token)
    next if present.include?(name)

    entry = synthesized_route(token)
    next if entry.nil?

    present << name
    transfers << entry
  end

  data.merge('transfers' => transfers)
end

# Where each stop name sits on the network drawing, poster coordinates, with the tram
# and trolleybus numbers whose lines run through each spot; built by
# tools/extract_map_labels.py. Names are matched the way that script keys them.
MAP_LABELS = JSON.parse(File.read(File.join(__dir__, 'data', 'map_labels.json'))).freeze
# Stop code -> {at: spots, walk: nil | the pinned stop it points at}, for stops the name
# cannot place: Бандери (one marker per direction), tram/trolleybus stops the drawing does
# not label, and stops off the drawing within a short walk of one on it.
MAP_STOP_PINS = JSON.parse(File.read(File.join(__dir__, 'data', 'map_stop_pins.json'))).freeze

ELECTRIC_TYPES = %w[tram trolleybus trol].freeze

ICON_HREFS = Dir[File.join(__dir__, 'public', 'icons', '*.svg')].to_h do |path|
  [File.basename(path, '.svg'), "data:image/svg+xml;base64,#{Base64.strict_encode64(File.binread(path))}"]
end.freeze

# The drawing's tram (1-9) and trolleybus (22-38) lines, keyed by the colour each is drawn
# in, as tools/extract_map_labels.py reads them. A line's stroke and its end badge's fill
# differ by a shade, so every colour the route groups use is matched to the nearest here.
ROUTE_COLOURS = {
  '#e41e0e' => 1, '#915134' => 2, '#4baf50' => 3, '#009bd6' => 4, '#933d90' => 6, '#0c67b1' => 7, '#929292' => 8,
  '#0f5c1c' => 9, '#359a7a' => 22, '#ba7f5e' => 23, '#e8e348' => 24, '#e94d09' => 25, '#afca06' => 27,
  '#25328a' => 29, '#f086a9' => 30, '#078e2e' => 31, '#e50063' => 32, '#6f7e28' => 33, '#9c0b01' => 38,
}.freeze
# The drawing's groups that hold route lines and their end badges.
ROUTE_GROUPS = %w[scheme-tmp-29 scheme-routes scheme-tmp-30 scheme-anna scheme-numbers-bold].freeze

def route_of_colour(hex)
  rgb = ->(h) { [h[1, 2], h[3, 2], h[5, 2]].map { |c| c.to_i(16) } }
  off = ->(c) { rgb.(c).zip(rgb.(hex)).sum { |a, b| (a - b)**2 } }
  best = ROUTE_COLOURS.keys.min_by(&off)
  ROUTE_COLOURS[best] if off.(best) < 300
end

# Every colour drawn in the route groups -> the route it belongs to.
ROUTE_INK = begin
  svg = File.read(File.join(__dir__, 'views', 'scheme.erb'), encoding: 'utf-8')
  ROUTE_GROUPS.flat_map do |group|
    body = svg[/<g id="#{group}">\n(.*?)\n<\/g>/m, 1].to_s
    body.scan(/(?:stroke|fill)="(#\h{6})"/).flatten
  end.uniq.to_h { |hex| [hex, route_of_colour(hex)] }.compact.freeze
end

# The colours of the drawing's lines that do not serve this stop, to fade so its own stand
# out; none for a stop with no tram or trolleybus line on the drawing (buses are not drawn).
def faded_route_colours(transfers)
  ours = Array(transfers).select { |t| ELECTRIC_TYPES.include?(t['vehicle_type']) }
                         .map { |t| t['route'].to_s.gsub(/\D/, '').to_i }
  return [] if (ROUTE_INK.values & ours).empty?

  ROUTE_INK.reject { |_, route| ours.include?(route) }.keys.sort
end

# CSS fading those colours. An end badge is its fill followed by the path of each digit,
# white or (on the light badges) black, so the digits go with it.
def faded_routes_css(transfers)
  faded = faded_route_colours(transfers)
  return nil if faded.empty?

  selectors = faded.flat_map do |c|
    lines = ROUTE_GROUPS.map { |g| %(##{g} [stroke="#{c}"], ##{g} [fill="#{c}"]) }
    digits = %w[#ffffff #1a1a18].flat_map do |d|
      badge = %(#scheme-numbers-bold [fill="#{c}"])
      [%(#{badge} + [fill="#{d}"]), %(#{badge} + [fill="#{d}"] + [fill="#{d}"])]
    end
    lines + digits
  end
  "#{selectors.join(",\n")} { opacity: 0.2 }"
end

# Some names sit on the drawing twice, once per line (Залізняка: trolleybuses 22/30 and
# tram 2 stop apart), so keep the spots on this stop's own lines. A stop on none of
# them (buses only, or a line the drawing does not pin there) keeps them all.
def map_pins_for(name, transfers)
  pins = MAP_LABELS.fetch(name.to_s.downcase.gsub(/[^[:alnum:]]/, ''), [])
  lines = Array(transfers).select { |t| ELECTRIC_TYPES.include?(t['vehicle_type']) }
                          .map { |t| t['route'].to_s.gsub(/\D/, '').to_i }
  ours = pins.select { |_, _, served| (Array(served) & lines).any? }
  (ours.empty? ? pins : ours).map { |x, y, _| [x, y] }
end

# What to draw for a stop: the spots to pin, and for a stop the drawing does not carry, the
# nearby stop those spots belong to (name, English name, metres away as the crow flies).
def map_spot_for(code, name, transfers)
  entry = MAP_STOP_PINS[code.to_s]
  return { pins: map_pins_for(name, transfers), walk: nil } unless entry

  walk = entry['walk'] && entry['walk'].merge('name_en' => eng_name_for(entry['walk']['code'], entry['walk']['name_en']))
  { pins: entry['at'], walk: walk }
end

# The schema's route-direction column, top right: one section per vehicle type, stacked
# tram, trolleybus, bus, each a header and one row per route. Coordinates are the
# column's own (before its translate(-642.2, -270)). The drawing's legend starts below
# DIRECTIONS_BOTTOM, so a column that would run into it is scaled down to fit.
DIRECTIONS_TOP = 813.0
DIRECTIONS_BOTTOM = 3500.0
DIRECTIONS_ROW = 119.87
# Header baseline to the next section's header, less one row per route above it.
DIRECTIONS_SECTION_GAP = 325.41
# Header baseline to the bottom of the last row's English line, less one row per route.
DIRECTIONS_SECTION_TAIL = 78.73

def directions_layout(transfers)
  y = 873.0
  sections = %i[tram trol bus].filter_map do |type|
    rows = Array(transfers[type]).length
    next if rows.zero?

    section = { type: type, header_y: y, bottom: y + DIRECTIONS_SECTION_TAIL + DIRECTIONS_ROW * rows }
    y += DIRECTIONS_SECTION_GAP + DIRECTIONS_ROW * rows
    section
  end

  bottom = sections.empty? ? DIRECTIONS_TOP : sections.last[:bottom]
  scale = [1.0, (DIRECTIONS_BOTTOM - DIRECTIONS_TOP) / (bottom - DIRECTIONS_TOP)].min
  { sections: sections.to_h { |s| [s[:type], s[:header_y]] }, scale: scale }
end

def route_tokens(value)
  value.to_s.split(',').map(&:strip).reject(&:empty?)
end

# The API has no running times between stops, so each stop's minutes from the one the sheet
# is for come from the straight-line distance along the route.
# shortcut: 215 m/min is fitted to the city's Т03 sheet and ignores road curvature and
# dwell time, swap in real running times if the API ever carries them.
METRES_PER_MINUTE = 215.0

def metres_between(a, b)
  rad = Math::PI / 180
  dlat = (b[0] - a[0]) * rad
  dlon = (b[1] - a[1]) * rad
  h = Math.sin(dlat / 2)**2 + Math.cos(a[0] * rad) * Math.cos(b[0] * rad) * Math.sin(dlon / 2)**2
  12_742_000 * Math.asin(Math.sqrt(h))
end

# A stop sheet for one route: the stops from this one to the end of the line with minutes
# to each, and the departures from here by hour, per day column (see below). nil when
# the route does not leave from this stop, as the API carries departures only for a line's
# terminal stops.
def schedule_for(stop_code, transfer, route)
  stops = Array(route['stops'][transfer['direction_id'].to_i])
  at = stops.index { |s| s['code'].to_i == stop_code.to_i }
  return nil if at.nil?

  # The API's weekend is Saturday and Sunday merged, so a route whose two days differ gets
  # a column for each; otherwise one weekend column.
  schedule = stops[at]['schedule'] || {}
  saturday = schedule['saturday'] || schedule['weekend']
  sunday = schedule['sunday'] || schedule['weekend']
  days = { 'workday' => schedule['workday'] }
  days.merge!(saturday == sunday ? { 'weekend' => saturday } : { 'saturday' => saturday, 'sunday' => sunday })

  departures = days.transform_values do |times|
    Array(times).group_by { |t| t[0, 2].to_i }.transform_values { |ts| ts.map { |t| t[3, 2].to_i }.sort }
  end
  return nil if departures.values.all?(&:empty?)

  walked = 0.0
  next_stops = stops[at..].each_cons(2).map do |from, to|
    walked += metres_between(from['loc'], to['loc'])
    { 'name' => to['name'], 'code' => to['code'], 'minutes' => [1, (walked / METRES_PER_MINUTE).round].max,
      'loc' => to['loc'], 'transfers' => Array(to['transfers']) }
  end
  # A line often ends on two same-named stops (arrival and terminus): list it once, as the last.
  next_stops = next_stops.chunk_while { |a, b| a['name'] == b['name'] }.map do |run|
    run.last.merge('transfers' => run.flat_map { |s| s['transfers'] }.uniq { |t| t['route'] })
  end

  here = { 'code' => stops[at]['code'], 'loc' => stops[at]['loc'], 'transfers' => Array(stops[at]['transfers']) }
  { departures: departures, next_stops: skip_suburbs(next_stops, here), here: here }
end

SUBURB_PREFIXES = [
  'Винники, ', 'Винники. ', 'Дубляни, ', 'Брюховичі, ', 'Брюховичі. ', 'Великий Дорошів, ',
  'Підрясне, ', 'Рясне-Руське, ', 'Воля Гамулецька, ', 'Гряда, ', 'Завадів, ', 'Зашків, ',
  'Малехів, ', 'Лисиничі, ', 'Підбірці, ', 'Великі Грибовичі, ', 'Малі грибовичі, ',
  'Малі Грибовичі, ', 'Муроване, ', 'Рудно, ', 'Рудне, ',
  'Зарудці, ', 'Збиранка, ', 'Малі Підліски, ', 'Ситихів, ', 'Сороки-Львівські, '
].freeze

def suburb?(name)
  SUBURB_PREFIXES.any? { |p| name.to_s.start_with?(p) }
end

# Only the ends of a line matter in a suburb: the sheet's own stop and the last one. Each run
# of suburb stops between them folds into a gap row, which takes a row like any other before
# the long-line elision runs; gaps that elision then lands next to each other merge into one.
def skip_suburbs(stops, here)
  rows = stops.each_with_index.map do |s, i|
    i < stops.length - 1 && suburb?(s['name']) ? { 'gap' => true, 'transfers' => [] } : s
  end
  rows = elide_middle(rows.chunk_while { |a, b| a['gap'] && b['gap'] }.map(&:first))
  rows = rows.chunk_while { |a, b| a['gap'] && b['gap'] }.map(&:first)
  rows.each_with_index.map { |r, i| r['gap'] ? gap_row(i.zero? ? here : rows[i - 1], rows[i + 1]) : r }
end

# The sheet's stop list stays readable up to MAX_NEXT_STOPS rows; a longer line keeps its
# first and last stops and gives up the middle to a gap row. A line that starts and ends in
# quiet suburbs instead keeps a few stops at each end and an island between them: the stop
# with the most interchanges and one stop either side, or two islands when two stops share
# the most, each with a gap row on either side. Gap rows carry the routes running on both
# sides of them so their lanes go on across.
MAX_NEXT_STOPS = 15
EDGE_STOPS = 3

def elide_middle(stops)
  return stops if stops.length <= MAX_NEXT_STOPS

  # Only trams and trolleybuses count: the sheet never draws buses.
  count = ->(at) { stops[at]['transfers'].count { |t| ELECTRIC.include?(vehicle_type_of(t)) } }
  interchanges = ->(range) { range.sum(&count) }
  keep = (MAX_NEXT_STOPS - 1) / 2
  single = [0...keep, (stops.length - (MAX_NEXT_STOPS - 1 - keep))...stops.length]

  # A hub's island keeps a hidden stop between it and the ends, and two islands one between them.
  hubs = ((EDGE_STOPS + 2)..(stops.length - EDGE_STOPS - 3)).sort_by { |at| [-count.(at), -interchanges.((at - 1)..(at + 1)), at] }
  first = hubs.first
  second = hubs.find { |at| count.(at) == count.(first) && (at - first).abs > 3 }
  islands = [first, second].compact.sort.map { |at| (at - 1)..(at + 1) }
  double = [0...EDGE_STOPS, *islands, (stops.length - EDGE_STOPS)...stops.length]

  pieces = double.sum(&interchanges) > single.sum(&interchanges) ? double : single
  pieces.map { |r| stops[r] }.reduce { |rows, piece| [*rows, gap_row(rows.last, piece.first), *piece] }
end

def gap_row(before, after)
  routes = after['transfers'].map { |t| t['route'] }
  { 'gap' => true, 'transfers' => before['transfers'].select { |t| routes.include?(t['route']) } }
end

ELECTRIC = %i[tram trol].freeze

def vehicle_type_of(transfer)
  VEHICLE_TYPES.fetch(transfer['vehicle_type'], :bus)
end

# The sheet's stop list draws other routes as lanes beside its line, over the rows (0 is
# the stop the sheet is for) where both stop, split into unbroken runs: the sheet route's
# own kind for a tram or trolleybus, both of those for a bus. Never buses. Beside a bus a
# lane must run on for two stops or more: one that only crosses it is an interchange. The
# lane that stays longest sits next to the line, so the shorter ones peel off outside.
def parallel_lanes(route, rows)
  type = vehicle_type_of(route)
  kinds = ELECTRIC.include?(type) ? [type] : ELECTRIC

  at = Hash.new { |h, k| h[k] = { route: nil, rows: [] } }
  rows.each_with_index do |transfers, i|
    Array(transfers).each do |t|
      next if !kinds.include?(vehicle_type_of(t)) || t['route'] == route['route']

      at[t['route']][:route] ||= t
      at[t['route']][:rows] << i
    end
  end

  lanes = at.values.map do |lane|
    runs = lane[:rows].uniq.slice_when { |a, b| b != a + 1 }.map { |run| [run.first, run.last] }
    runs.reject! { |a, b| a == b } if kinds == ELECTRIC
    { route: lane[:route], runs: runs } unless runs.empty?
  end.compact
  lanes.sort_by { |lane| [-lane[:runs].last.last, lane[:runs].first.first, lane[:route]['route'].to_s] }
end

# The interchanges written to the left of a stop: trams and trolleybuses of a kind other
# than the sheet route's, grouped by kind, less those drawn as lanes there. Never buses.
def other_electric(route, transfers, laned = [])
  type = vehicle_type_of(route)
  Array(transfers).select { |t| ELECTRIC.include?(vehicle_type_of(t)) && vehicle_type_of(t) != type }
                  .reject { |t| laned.include?(t['route']) }
                  .uniq { |t| t['route'] }
                  .sort_by { |t| [ELECTRIC.index(vehicle_type_of(t)), t['route'].to_s] }
                  .group_by { |t| vehicle_type_of(t) }
end

# A route's two directions as one line, left to right: a column per stop, on `way` :both, :out
# or :back. Where the two use different stops the columns take turns.
def line_columns(directions)
  out, back = [Array(directions[0]), Array(directions[1]).reverse].map do |stops|
    # A terminus often has an arrival and a departure pole under one name.
    stops.chunk_while { |a, b| a['name'] == b['name'] }.map { |poles| { name: poles.first['name'], poles: poles } }
  end

  columns = []
  i = j = 0
  [*common_stops(out.map { |s| s[:name] }, back.map { |s| s[:name] }), [out.length, back.length]].each do |to_i, to_j|
    ahead = { out: out[i...to_i], back: back[j...to_j] }
    turns = ahead.flat_map { |way, stops| stops.each_with_index.map { |s, k| [(k + 0.5) / stops.length, s.merge(way: way)] } }
    columns.concat(turns.sort_by.with_index { |(at, _), k| [at, k] }.map(&:last))
    columns << out[to_i].merge(poles: out[to_i][:poles] + back[to_j][:poles], way: :both) if to_i < out.length
    i = to_i + 1
    j = to_j + 1
  end
  columns
end

# Index pairs of the longest common subsequence of two lists.
def common_stops(a, b)
  length = Array.new(a.length + 1) { Array.new(b.length + 1, 0) }
  (a.length - 1).downto(0) do |i|
    (b.length - 1).downto(0) do |j|
      length[i][j] = a[i] == b[j] ? length[i + 1][j + 1] + 1 : [length[i + 1][j], length[i][j + 1]].max
    end
  end

  pairs = []
  i = j = 0
  while i < a.length && j < b.length
    if a[i] == b[j]
      pairs << [i, j]
      i += 1
      j += 1
    elsif length[i + 1][j] >= length[i][j + 1]
      i += 1
    else
      j += 1
    end
  end
  pairs
end

# Trams and trolleybuses to change to at a column's stop, trams first, in number order: those
# at its own poles and at any pole within LINE_TRANSFER_METRES. Never buses. `running` holds
# the city's electric routes by badge name. Each comes with how far its nearest pole is and
# with its poles at this very stop: the column's own, or others of the same name.
LINE_TRANSFER_METRES = 150

def line_transfers(column, all_stops, running, own)
  codes = column[:poles].map { |p| p['code'] }
  places = column[:poles].filter_map { |p| p['loc'] }
  met = Hash.new { |h, name| h[name] = { metres: LINE_TRANSFER_METRES, poles: [] } }
  column[:poles].each do |p|
    Array(p['transfers']).each { |t| met[normalize_route_name(t['route'])].tap { |m| m[:metres] = 0; m[:poles] |= [p['code']] } }
  end
  all_stops.each do |s|
    metres = places.map { |at| metres_between(at, s['location']) }.min if s['location']
    next if metres.nil? || metres > LINE_TRANSFER_METRES

    Array(s['routes']).each do |name|
      m = met[normalize_route_name(name)]
      m[:metres] = [m[:metres], metres].min
      m[:poles] |= [s['code']] if codes.include?(s['code']) || fixed_stop_name(s['name']) == column[:name]
    end
  end
  met.filter_map { |name, m| [running[name], m] if running[name] && name != own }
     .sort_by { |r, _| [ELECTRIC.index(r[:type]), r[:name][/\d+/].to_i] }.to_h
end

# The city's bus stations, which the API does not list: places from OpenStreetMap, names as on
# the stops beside them. The one by the railway station is named as on the city's tram plate 1.
BUS_STATIONS = [
  { name: 'Автовокзал', name_en: 'Main Bus station', loc: [49.786753, 24.016223] },
  { name: 'Автостанція №2', name_en: 'Bus station #2', loc: [49.863965, 24.051646] },
  { name: 'Автостанція №4', name_en: 'Bus station #4', loc: [49.851211, 23.991396] },
  { name: 'Автостанція №5', name_en: 'Bus station #5', loc: [49.807219, 24.061264] },
  { name: 'Автостанція №6', name_en: 'Bus station #6', loc: [49.835853, 24.071894] },
  { name: 'Автостанція Західна', name_en: 'Zakhidna Bus station', loc: [49.821053, 23.920310] },
  { name: 'Автовокзал Двірцевий', name_en: 'Dvirtsevyi Bus station', loc: [49.840386, 23.995709] }
].freeze

# As far as tram 2's last stop is from bus station 6, which the city's plate shows there.
BUS_STATION_METRES = 300

# The API names train stations in Ukrainian only.
RAIL_STATIONS_EN = {
  'Львів-Головний' => 'Lviv-Holovnyi',
  'Львів-Приміський' => 'Lviv-Prymiskyi',
  'Підзамче' => 'Pidzamche',
  'Клепарів' => 'Klepariv',
  'Батарівка' => 'Batarivka',
  'Рясне' => 'Riasne',
  'Брюховичі' => 'Briukhovychi',
  'Городоцька' => 'Horodotska',
  '5-й Парк' => '5th Park',
  'Скнилів' => 'Sknyliv',
  'Рудне' => 'Rudne',
  'Коновальця' => 'Konovaltsia',
  'Персенківка' => 'Persenkivka',
  'Зубрівська' => 'Zubrivska',
  'Сихів' => 'Sykhiv',
  'Зимна Вода' => 'Zymna Voda',
  'Зашків' => 'Zashkiv',
  'Завадів' => 'Zavadiv',
  'Підбірці' => 'Pidbirtsi',
  'Дубляни-Львівські' => 'Dubliany-Lvivski'
}.freeze

# The train and bus stations to change to at each of a line's columns: the train station the
# API gives the stop, and each bus station at the line's nearest stop within a walk.
def line_stations(columns)
  stations = columns.map do |c|
    rail = c[:poles].filter_map { |p| p.dig('rail_station', 'name') }.first
    rail ? [{ kind: :rail, name: rail, name_en: RAIL_STATIONS_EN[rail].to_s }] : []
  end
  BUS_STATIONS.each do |station|
    metres = columns.map { |c| c[:poles].filter_map { |p| metres_between(station[:loc], p['loc']) if p['loc'] }.min || Float::INFINITY }
    at = metres.each_index.min_by { |i| metres[i] }
    stations[at] << { kind: :bus, name: station[:name], name_en: station[:name_en] } if metres[at] <= BUS_STATION_METRES
  end
  stations
end

# A tram or trolleybus line runs alongside others of its kind only where they use the same
# stop, so one that is merely near is a transfer there, and none if the next stop is shared.
# On a key stops plate `all` is the whole line, whose left out stops line_lanes asks about too.
def settle_lanes(columns, type, all = columns)
  return columns unless ELECTRIC.include?(type)

  all.each { |c| c[:served] = c[:transfers].select { |r| r[:type] == type && c[:met][r][:poles].any? } }
  columns.each_with_index do |c, i|
    beside = [columns[i - 1], columns[i + 1]].compact.flat_map { |n| n[:served] } if i.positive?
    beside ||= columns[1][:served]
    c[:transfers] -= beside.select { |r| r[:type] == type } - c[:served]
  end
end

# What stands below the lanes, in blocks: the transfers that are no lane at their stop, with the
# train station. Neighbouring stops with the very same share a block. A route in two blocks side
# by side stays in one only: where vehicles stop both ways, and then where it is nearer.
def line_blocks(columns, lanes)
  blocks = columns.each_with_index.map do |c, i|
    { stops: [i], routes: c[:transfers] - lanes.select { |l| l[:stops].include?(i) }.map { |l| l[:route] }, stations: c[:stations].to_a, tower: c[:name] == 'Площа Ринок' }
  end
  shown = ->(b) { b[:routes].any? || b[:stations].any? || b[:tower] }
  blocks = blocks.slice_when { |a, b| !shown.(a) || a[:tower] || b[:tower] || a[:routes] != b[:routes] || a[:stations] != b[:stations] }
                 .map { |same| same.first.merge(stops: same.flat_map { |b| b[:stops] }) }

  metres = ->(b, route) { b[:stops].map { |i| columns[i][:met][route][:metres] }.min }
  both_ways = ->(b) { ways = b[:stops].map { |i| columns[i][:way] }; ways.include?(:both) || (%i[out back] - ways).empty? }
  blocks.flat_map { |b| b[:routes] }.uniq.each do |route|
    kept = []
    blocks.select { |b| b[:routes].include?(route) }.sort_by { |b| [both_ways.(b) ? 0 : 1, metres.(b, route)] }.each do |b|
      beside = kept.any? { |k| both_ways.(k) && (k[:stops].first == b[:stops].last + 1 || b[:stops].first == k[:stops].last + 1) }
      beside ? b[:routes] -= [route] : kept << b
    end
  end
  blocks.select(&shown)
end

# Which way a route runs at a stop of the line, :out, :back or :both, by where its next stop
# (or else the one before) is on the line. `directions` are the route's own, `poles` its poles
# at the stop; nil when none of its other stops is on the line.
def way_along(columns, at, directions, poles)
  names = columns.map { |c| c[:name] }
  ways = directions.filter_map do |stops|
    i = stops.index { |s| poles.include?(s['code']) } or next
    place = ->(list) { list.filter_map { |s| names.index(s['name']) }.find { |k| k != at } }
    after = place.(stops[(i + 1)..])
    before = place.(stops[0...i].reverse)
    next if after.nil? && before.nil?

    (after ? after > at : before < at) ? :out : :back
  end.uniq
  ways.length > 1 ? :both : ways.first
end

# A long line's key stops, for a plate that leaves the rest out: both ends, then the stops where
# most routes meet, ones both ways make first, never two next to each other on the full line
# nor one stop twice. Where a line ends in a turning loop back to a stop, that stop is its end.
KEY_STOPS = 18

def key_columns(columns)
  return columns if columns.length <= KEY_STOPS

  both = columns.each_index.select { |i| columns[i][:way] == :both }
  first, last = [[0, both.first], [columns.length - 1, both.last]].map do |tip, turn|
    turn && columns[turn][:name] == columns[tip][:name] ? turn : tip
  end
  ranked = (first + 1...last).sort_by { |i| [-columns[i][:routes], columns[i][:way] == :both ? 0 : 1, i] }
  kept = ranked.each_with_object([first, last]) do |i, picks|
    picks << i if picks.length < KEY_STOPS && picks.none? { |k| (k - i).abs < 2 || columns[k][:name] == columns[i][:name] }
  end
  columns.values_at(*kept.sort)
end

# The routes running alongside a line, each unbroken run of shared stops a lane in a slot below
# it: the line's own kind for a tram or trolleybus, both of those for a bus, where one that only
# crosses is no lane. Nor is one met only at the terminus. The longest take the slots nearest
# the line. A stop only one way makes does not break a run, as the other way passes it by; one
# of `all` the line's stops that a key stops plate leaves out does, just as if it were drawn.
def line_lanes(columns, type, all = columns)
  kinds = ELECTRIC.include?(type) ? [type] : ELECTRIC
  used = ->(c) { c[:served] || c[:transfers] }
  alongside = columns.map(&used)
  places = columns.map { |c| all.index { |other| other.equal?(c) } }
  routes = alongside.flatten.uniq.select { |r| kinds.include?(r[:type]) }
  lanes = routes.flat_map do |route|
    at = columns.each_index.select { |i| alongside[i].include?(route) }
    at.slice_when { |a, b| all[places[a] + 1...places[b]].any? { |c| c[:way] == :both && !used.(c).include?(route) } }.map { |stops| { route: route, stops: stops } }
  end
  ends = [0, columns.length - 1]
  lanes.reject! { |lane| lane[:stops].one? && (kinds == ELECTRIC || ends.include?(lane[:stops].first)) }

  slots = []
  lanes.sort_by { |lane| [lane[:stops].first - lane[:stops].last, lane[:stops].first, lane[:route][:name]] }.each do |lane|
    first, last = lane[:stops].minmax
    # Lanes overhang their end stops, so two in one slot need a stop's gap between them.
    lane[:slot] = slots.index { |taken| taken.all? { |a, b| last + 1 < a || first > b + 1 } } || slots.length
    (slots[lane[:slot]] ||= []) << [first, last]
  end
end

class App < Sinatra::Base
  # Cloud Run gives the whole request 15s, and rendering the schema SVG is not
  # free, so the upstream call has to give up well before that.
  API_OPEN_TIMEOUT = 3
  API_READ_TIMEOUT = 8
  # Nearby interchanges on a schedule sheet: within a short walk, looked up for every stop
  # at once, and given up on as a whole after NEARBY_DEADLINE seconds.
  NEARBY_METRES = 200
  NEARBY_TIMEOUT = 2
  NEARBY_DEADLINE = 4

  # The schema SVG is 8-16 MB raw, ~2.5 MB gzipped; Cloud Run bills egress on
  # the bytes leaving the origin, before Cloudflare's own compression.
  use Rack::Deflater

  configure do
    set :server, :puma
    set :bind, '0.0.0.0'
  end

  before do
    headers 'X-Robots-Tag' => 'noindex, nofollow'
    # Errors stay uncached; a rendered drawing opts in with cache_at_edge.
    cache_control :no_store

    # ?only=А33 and ?only=A33 draw the same thing; one canonical Latin URL keeps
    # them one cache entry. Cyrillic А is %D0%90, Т is %D0%A2.
    latin = request.query_string.gsub(/%D0%(90|A2)/i) { $1 == '90' ? 'A' : 'T' }.tr('АТ', 'AT')
    redirect "#{request.path}?#{latin}", 301 unless latin == request.query_string
  end

  helpers do
    # Cloudflare keys on the full URL, so each ?only/add/remove/fade variant is
    # its own entry. The daily data refresh purges the `short` tag zone-wide,
    # so a drawing never outlives the stop data it was drawn from; `svg` purges
    # just the drawings.
    def cache_at_edge
      headers 'Cache-Control' => 'public, max-age=0, s-maxage=86400, stale-while-revalidate=86400',
              'Cache-Tag' => 'short,svg'
    end

    # Inlined, not linked: an SVG shown through <img> or saved to disk loads
    # nothing external, so a linked icon would vanish. Unknown names keep the link.
    def icon_href(name)
      ICON_HREFS.fetch(name.to_s) { "/icons/#{ERB::Util.url_encode(name)}.svg" }
    end

    def qr_svg(stop_code)
      RQRCode::QRCode.new("https://lad.lviv.ua/#{stop_code}").as_svg(
        offset: 0,
        color: '000',
        shape_rendering: 'crispEdges',
        module_size: 6,
        standalone: true
      ).to_s.sub('<?xml version="1.0" standalone="yes"?>', '')
    end

    # path is built by the caller from url_encode'd parts: Sinatra decodes %2F after
    # matching :code, so an unescaped one can climb out of the path.
    def api_get(path)
      Faraday.get("#{ENV['API_URL'] || 'https://api.lad.lviv.ua'}#{path}") do |req|
        req.options.open_timeout = API_OPEN_TIMEOUT
        req.options.timeout = API_READ_TIMEOUT
      end
    rescue Faraday::Error => e
      warn "upstream request failed for #{path}: #{e.class}: #{e.message}"
      halt 503, 'Сервіс тимчасово недоступний'
    end

    def parse_api_json(response)
      JSON.parse(response.body)
    rescue JSON::ParserError
      halt 503
    end

    def load_stop(stop_code)
      response = api_get("/stops/#{ERB::Util.url_encode(stop_code)}/static")

      halt 400, 'Код зупинки має бути числом, на кшталт 128' if response.status == 400
      halt 404, erb(:not_found, layout: false, content_type: 'text/html') if response.status == 404
      halt 503, 'Сервіс тимчасово недоступний' unless response.success?

      # The drawing's pins are filed under the API's own names, so that one is kept too.
      parse_api_json(response).tap { |stop| stop.merge!('api_name' => stop['name'], 'name' => fixed_stop_name(stop['name'])) }
    end

    # Trams and trolleybuses stopping within NEARBY_METRES of loc, from the stops there
    # other than code: the API lists a stop's transfers only for its own pole, and the
    # two kinds rarely share one. Decoration, so a failed or slow lookup gives none.
    def nearby_transfers(code, loc)
      return [] unless loc

      near = soft_api_json("/closest?latitude=#{loc[0].to_f}&longitude=#{loc[1].to_f}")
      Array(near).select do |s|
        s['code'].to_i != code.to_i && s['distance_meters'].to_f <= NEARBY_METRES &&
          Array(s['routes']).any? { |r| !r.to_s.match?(/\A[АAНN]/) }
      end.flat_map do |s|
        Array(soft_api_json("/stops/#{ERB::Util.url_encode(s['code'].to_s)}/static")&.fetch('transfers', nil))
      end
    end

    def soft_api_json(path)
      response = Faraday.get("#{ENV['API_URL'] || 'https://api.lad.lviv.ua'}#{path}") do |req|
        req.options.open_timeout = NEARBY_TIMEOUT
        req.options.timeout = NEARBY_TIMEOUT
      end
      response.success? ? JSON.parse(response.body) : nil
    rescue StandardError => e
      warn "nearby lookup failed for #{path}: #{e.class}: #{e.message}"
      nil
    end

    # Every stop or every route the API knows: 'stops' or 'routes'.
    def load_list(name)
      response = api_get("/#{name}.json")
      halt 503, 'Сервіс тимчасово недоступний' unless response.success?

      parse_api_json(response)
    end

    def load_route(route_id)
      response = api_get("/routes/static/#{ERB::Util.url_encode(route_id)}")
      halt 404, 'Немає такого маршруту' if response.status == 404
      halt 503, 'Сервіс тимчасово недоступний' unless response.success?

      parse_api_json(response).tap do |route|
        Array(route['stops']).flatten.each { |stop| stop['name'] = fixed_stop_name(stop['name']) if stop.is_a?(Hash) }
      end
    end
  end

  # The 2026 network drawing taken whole, with only the per-stop layer on top.
  get '/:code/schema' do
    stop_code = params['code']

    data = load_stop(stop_code)
    cache_at_edge
    data = apply_route_overrides(data, only: params['only'], add: params['add'], remove: params['remove'])
    transfers = get_transfers(data)

    data['name_en'] = eng_name_for(stop_code, data['eng_name'])

    erb :scheme,
    :locals => {
      data: data,
      transfers: transfers,
      # Off unless asked for: ?fade=1 dims the lines that do not serve this stop.
      fade: %w[1 true yes on].include?(params['fade'].to_s.downcase),
      spot: map_spot_for(stop_code, data['api_name'], data['transfers']),
      qrcode: qr_svg(stop_code)
    },
    content_type: 'image/svg+xml'
  end

  # The plate that goes inside the shelter: code, QR and name on one strip.
  # Shelters 4 m long take a 3000 mm plate, 5 m and longer take 4000 mm.
  get '/:code/panel' do
    stop_code = params['code']

    data = load_stop(stop_code)
    cache_at_edge
    data['name_en'] = eng_name_for(stop_code, data['eng_name'])

    erb :panel,
    :locals => {
      data: data,
      stop_code: stop_code,
      width: params['length'].to_s == '4' ? 3000 : 4000,
      qrcode: qr_svg(stop_code)
    },
    content_type: 'image/svg+xml'
  end

  # The departures sheet for one route from this stop (?route=Т03, else the first route
  # with departures here): hours by minutes for workdays and weekends, and the stops
  # ahead with minutes to each. The API lists departures only for a line's terminals.
  get '/:code/schedule' do
    stop_code = params['code']

    data = load_stop(stop_code)
    cache_at_edge
    wanted = params['route'].to_s.strip.empty? ? nil : normalize_route_name(params['route'])

    sheet = nil
    Array(data['transfers']).each do |t|
      next if wanted && normalize_route_name(t['route']) != wanted

      sheet = schedule_for(data['code'] || stop_code, t, load_route(t['id']))
      if sheet
        t['route_normalized'] = normalize_route_name(t['route'])
        sheet[:transfer] = t
        break
      end
    end
    halt 404, 'Для цієї зупинки немає розкладу відправлень' unless sheet

    rows = [sheet[:here], *sheet[:next_stops]]
    lookups = rows.map { |row| Thread.new { nearby_transfers(row['code'], row['loc']) } }
    deadline = Time.now + NEARBY_DEADLINE
    rows.zip(lookups) do |row, lookup|
      row['nearby'] = lookup.join([deadline - Time.now, 0].max) ? lookup.value : []
    end

    data['name_en'] = eng_name_for(stop_code, data['eng_name'])
    # A route's stops come without English names; the list of all stops has them.
    english = load_list('stops').to_h { |s| [s['code'], s['eng_name']] }
    sheet[:next_stops].each { |s| s['name_en'] = eng_name_for(s['code'], english[s['code']]) unless s['gap'] }

    erb :schedule,
    :locals => { data: data, sheet: sheet },
    content_type: 'image/svg+xml'
  end

  # The line diagram for inside the vehicle, in the style of the city's tram plates: every stop
  # of a route, both ways on one line, with the trams, trolleybuses and trains to change to.
  # ?length= is the plate's length in mm; without it a line of many stops gets a longer plate, so
  # that names do not crowd. ?stops=key keeps only the key stops of a long line.
  LINE_PITCH = 24
  LINE_MARGINS = 118 # 36 mm before the first stop, 82 after the last for the route's badge

  get '/route/:name' do
    route = load_route(params['name'])
    columns = line_columns(Array(route['stops']))
    halt 404, 'Немає такого маршруту' if columns.length < 2

    # The lists with every pole's place and current English name, and every route's colour.
    all_stops, all_routes = %w[stops routes].map { |list| load_list(list) }
    english = all_stops.to_h { |s| [s['code'], s['eng_name']] }
    serving = all_stops.to_h { |s| [s['code'], Array(s['routes'])] }
    # Trolleybuses are "Тр30" among routes and "Т30" at stops.
    badge = ->(name) { normalize_route_name(name.to_s.sub(/\AТр/, 'Т')) }
    own = badge.(route['route_short_name'])
    running = all_routes.map { |r| { name: badge.(r['short_name']), type: vehicle_type_of('vehicle_type' => r['type']), color: r['color'], id: r['external_id'] } }
                        .select { |r| ELECTRIC.include?(r[:type]) }.to_h { |r| [r[:name], r] }

    columns.each do |c|
      c[:name_en] = c[:poles].map { |p| eng_name_for(p['code'], english[p['code']]) }.find { |n| !n.empty? }.to_s
      c[:met] = line_transfers(c, all_stops, running, own)
      c[:transfers] = c[:met].keys
      c[:routes] = (c[:poles].flat_map { |p| serving[p['code']] || [] }.map { |n| normalize_route_name(n) } | c[:transfers].map { |r| r[:name] }).length
    end
    type = vehicle_type_of('vehicle_type' => route['type'])
    shown = params['stops'] == 'key' ? key_columns(columns) : columns
    shown.zip(line_stations(shown)) { |c, stations| c[:stations] = stations }
    lanes = line_lanes(settle_lanes(shown, type, columns), type, columns)
    # Where the line stops one way only, so may a tram or trolleybus alongside: its arrow.
    (ELECTRIC.include?(type) ? lanes : []).each do |lane|
      single = lane[:stops].reject { |i| shown[i][:way] == :both }
      next if single.empty?

      directions = Array(load_route(lane[:route][:id])['stops'])
      lane[:ways] = single.to_h { |i| [i, way_along(columns, columns.index(shown[i]), directions, shown[i][:met][lane[:route]][:poles])] }
    end
    length = params['length'].to_i
    length = LINE_MARGINS + LINE_PITCH * (shown.length - 1) unless length.positive?
    cache_at_edge

    erb :line,
    :locals => {
      color: route['color'] || '#0E4F95',
      type: type,
      badge: own,
      columns: shown,
      lanes: lanes,
      partial: shown.length < columns.length,
      length: length.clamp(710, 3000),
      qrcode: qr_svg('')
    },
    content_type: 'image/svg+xml'
  end

  # schema-1 was where the 2026 poster lived while the old one still held /schema.
  get '/:code/schema-1' do
    query = request.query_string.empty? ? '' : "?#{request.query_string}"
    redirect "/#{ERB::Util.url_encode(params['code'])}/schema#{query}", 301
  end

  # get '/:code.pdf' do
  #   require 'pdfkit'


  #   stop_code = params['code']

  #   kit = PDFKit.new("http://localhost:4567/#{stop_code}", {
  #       'page-height' => '350mm',
  #       'page-width'=> '500mm',
  #       'margin-top' => 0,
  #       'margin-right' => 0,
  #       'margin-bottom' => 0,
  #       'margin-left' => 0,
  #       'zoom' => 0.5,
  #   })

  #   pdf = kit.to_pdf
  #   if (params[:download])
  #     return 'Not implemented'
  #     io = StringIO.new(pdf)
  #     send_file(io, :disposition => 'attachment', :filename => "#{stop_code}.pdf")
  #   end

  #   content_type 'application/pdf'
  #   pdf
  # end

  get '/:code' do
    stop_code = params['code']

    data = load_stop(stop_code)
    cache_at_edge
    data = apply_route_overrides(data, only: params['only'], add: params['add'], remove: params['remove'])
    transfers = get_transfers(data)

    n = detect_layout(transfers)

    SUBURB_PREFIXES.each { |s| data['name'] = data['name'].to_s.sub(s, '') }
    data['name'] = data['name'].to_s.sub(/\A./, &:upcase)

    erb "layout-#{n}".to_sym,
    :locals => {
      data: data,
      transfers: transfers,
      qrcode: qr_svg(stop_code),
    },
    content_type: 'image/svg+xml'
  end

end

App.run! if __FILE__ == $0
