# 🚋 timetable-offline

**Printable stop stickers for Lviv public transport.** Give it a stop code, get back an SVG you can send straight to a printer and glue to a pole.

[![Ruby](https://img.shields.io/badge/ruby-3.3-CC342D?logo=ruby&logoColor=white)](https://www.ruby-lang.org/)
[![Sinatra](https://img.shields.io/badge/sinatra-4.2-000000)](https://sinatrarb.com/)
[![Cloud Run](https://img.shields.io/badge/deploy-Cloud%20Run-4285F4?logo=googlecloud&logoColor=white)](https://cloud.google.com/run)
[![License: MIT](https://img.shields.io/badge/license-MIT-brightgreen)](LICENSE)

🔗 Live at **[offline.lad.lviv.ua](https://offline.lad.lviv.ua/80)** · data from **[api.lad.lviv.ua](https://api.lad.lviv.ua)**

---

## 📸 What it makes

Every sticker is generated on the fly, no design tool involved. The layout is picked automatically from how many routes actually stop there.

### `GET /:code` — the stop sticker

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/stop-2.png" alt="Stop 2, two tram routes"><br>
      <b><code>/2</code></b> · Площа Старий Ринок<br>
      <sub>2 trams → <code>layout-3</code></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/stop-80.png" alt="Stop 80, three buses and a trolleybus"><br>
      <b><code>/80</code></b> · Стрийський ринок<br>
      <sub>3 buses + 1 trolleybus → <code>layout-8</code></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/stop-7.png" alt="Stop 7, twenty-two bus routes"><br>
      <b><code>/7</code></b> · Проспект Чорновола<br>
      <sub>22 buses → <code>layout-28</code></sub>
    </td>
  </tr>
</table>

🎨 Vehicle type is encoded in the badge shape, not just colour — 🔷 diamond for trams, ⭕ circle for buses, ▫️ rounded square for trolleybuses. The QR code points back at the live timetable for that stop.

### `GET /:code/schema` — the whole network, with you-are-here

<p align="center">
  <img src="docs/schema-80.png" alt="The 2026 Lviv network drawing with stop 80 pinned on the map" width="900">
</p>

A bilingual 8386×7205 poster built on the 2026 network drawing: the stop's name, code and routes in the corner, and a pin on the map where it is. Printed on the back of the sticker.

With `?fade=1` the stop's own tram and trolleybus lines stay bold and every other line fades, so its routes read across the city; by default every line is drawn as is. The direction lists on the right stack per vehicle type and shrink to fit above the legend.

The green you-are-here pin sits on the stop's own marker. The drawing has no text, only glyph outlines, so `tools/extract_map_labels.py` spells the labels back out, matches them to `api.lad.lviv.ua/stops.json` names, reads which route lines run through each marker, and writes `data/map_labels.json` (name → marker positions and their routes) plus `data/map_stop_pins.json` (hand-placed stops, by code); rerun it when the drawing changes. A name on two lines keeps only the pin on the stop's own line. A tram or trolleybus stop the drawing does not label is placed on its own line's marker from its real position; any other stop within 500 m of a pinned one gets a dashed ring on that stop and a caption naming it (within 100 m it counts as the same stop); further out, no pin. The old `/:code/schema-1` redirects here.

### `GET /:code/schedule` — departures from a terminal stop

A4 landscape sheet (3508×2480) for one route at its terminal stop: hours by minutes for workdays and weekends, and the stops ahead with minutes to each plus transfer badges. `?route=Т03` picks the route, otherwise the first one with departures here. 404 when the stop is not a terminal of any of its routes, since the API carries departures only there. Minutes to later stops are estimated from straight-line distance at 215 m/min; the API has no running times. Saturday and Sunday share one "weekend" column, or get a column each on routes where their timetables differ (the API's `weekend` is the two merged).

### `GET /:code/panel` — the plate inside the shelter

A 4000 × 300 mm strip (`?length=4` for a 3000 mm plate, for 4 m shelters), drawn on the city's CorelDRAW template "Топер2": stop code, QR and site link to arrivals (in place of the template's SMS lines, as on the plates already up), and the Ukrainian and English names either side of the divider bar. The template is 3000 mm; the 4000 mm plate moves the names half the extra length right. Text is set in NatGrotesk. Its source is `public/fonts/NatGrotesk/NatGrotesk-Regular.svg`, an SVG font (Corel's export, plus the space glyph it lacked), which Chrome and Firefox do not render; `tools/natgrotesk_otf.py` turns it into `NatGrotesk-Regular.otf`, which the panel embeds, so browsers and wkhtmltopdf draw the same face. Rerun the script if the SVG font changes. The SVG font's glyph advances also measure the names, so long ones shrink to fit, both at the same size, and a stop with no English name gets its name centred on the bar without it.

### `GET /route/:name` — the line diagram inside the vehicle

<p align="center">
  <img src="docs/route-t30.png" alt="Trolleybus 30 as a line diagram with stops and transfers" width="900">
</p>

A 710 × 230 mm plate with every stop of a route (`/route/T30`, `/route/А46`), in the size and style of the inner side of the [city's tram plates](https://transport.lviv.ua/tablychky/), designed by Єгор Каліберда. A line of more than 25 stops gets a longer plate, 24 mm for each stop (А47, 59 stops: 1510 mm); `?length=` sets the length in mm instead, from 710 to 3000.

`?stops=key` keeps a long line on 710 mm: its two ends and the stops where most routes meet, up to 18 in all, never two neighbours nor one stop twice, with a note that these are key stops only (`key_columns`). A line of 18 stops or fewer is drawn whole.

Both directions share one line; a stop only one of them makes carries an arrow. Trams or trolleybuses running alongside are thin lanes under the line, the route's own kind only, or both kinds under a bus (`line_lanes`). Beside a tram or trolleybus a lane covers only the stops both use, and at a one-way stop carries its own arrow, read from that route's stop order. Transfers of the other kind, those that only cross a bus route or are met only at the terminus, the suburban train station the API links to a stop, and the bus stations stand below it (under Площа Ринок, the Town Hall tower), tied to their stop with a dotted line when lanes push them far down. Neighbouring stops with the very same transfers share one block, tied to each of them. A transfer possible at two blocks side by side is shown at one only: where vehicles stop both ways, and then where it is nearer. Transfers are looked up at poles within 150 m; city buses are never shown. The API does not list bus stations, so their places are in `app.rb` (`BUS_STATIONS`, from OpenStreetMap), each shown at the line's nearest stop within 300 m. The logos of the City Service Centre (ЦМС) and of the designer, taken from the city's own plate files, stand at the bottom right (`public/icons/plate-credits.svg`), or further left where transfers need the room. 404 for a route the API does not know.

### `?only=` / `?add=` / `?remove=` — fixing up the route list

Upstream data lags reality, so the sticker and the schema take three optional comma-separated params:

```
/80?add=A46,T02&remove=T03,A47
/80?only=A18,A57
```

`only` is the whole route list, in the order written — names the API lists for the stop keep their upstream data, names it does not are built from the name alone, and everything else is dropped. The three are applied in order: `only`, then `remove`, then `add`. Names are matched after normalisation, so `A47`, Cyrillic `А47` and `47` all mean the same route; a route the stop already has is never added twice, and a name that is not a plain badge (`t2`, `47a`, `airport`) is ignored. Vehicle type of an added route comes from its prefix — `Т`/`T` trolleybus, `А`/`A` bus, `Н`/`N` night, bare digits tram — and its destination is left blank, because the API only names end stops for routes it says serve the stop.

---

## 🧠 How it works

```
GET /80
  │
  ├─ 🌐  fetch https://api.lad.lviv.ua/stops/80/static   (3s connect, 8s read)
  ├─ 🚌  bucket routes into tram / trolleybus / bus / night
  ├─ 📐  detect_layout → 3, 8 or 28 (how many types, how many routes)
  ├─ 🔳  render a QR code for lad.lviv.ua/80
  └─ 🖨️  ERB-render views/layout-N.erb  →  image/svg+xml
```

There is no database and no build step. Fonts are base64-embedded into the SVG, and every route badge in `public/icons/` is a hand-made file, so the output is one self-contained document that prints identically anywhere.

### Layout picking

| Layout | When | Capacity |
|---|---|---|
| `layout-3` | one vehicle type, ≤3 routes | 3 badges in a row |
| `layout-8` | one type, ≤8 routes; or two types, ≤4 per type | 2 rows of 4 |
| `layout-28` | everything else | 7 columns × 4 rows |

Badge sizes and positions follow the city's sign guide ("Керівництво з дизайну табличок", 2023): `sign_mm` turns its millimetres into drawing units. Trolleybus badges are smaller than bus and tram ones there. The stop name goes in the top left corner without its village; one too long for the line is printed short (`SHORT_NAMES`) or shrunk, and `layout-8` and `layout-28` sit lower than the guide to clear it.

Beyond `layout-28`'s grid the icons would collide with the QR block, so indexes are clamped rather than allowed to run off the canvas.

---

## 🏃 Running it

```bash
make up
```

Regenerates `Gemfile.lock` in `ruby:3.3-alpine`, builds the production image, then brings it up with docker-compose on **http://localhost:4567**.

Bare Ruby works too, if you have 3.3 around:

```bash
bundle install && ruby app.rb
```

### 🧪 Tests

```bash
make test
```

Runs RSpec inside `ruby:3.3-alpine`, the same image production uses. The suite stubs the upstream API with WebMock, so it needs no network.

### 🚀 Deploy

```bash
make deploy
```

Builds `linux/amd64`, pushes to `europe-north1-docker.pkg.dev/timetable-252615/timetable/timetable-offline`, and rolls the new image out to Cloud Run — then prints the service URL and the revision that ended up live. Pushing the image alone does **not** deploy it; the service keeps serving its current revision until `gcloud run deploy` runs.

Roll back to a previous revision:

```bash
gcloud run services update-traffic timetable-offline --project timetable-252615 --region europe-north1 --to-revisions REVISION_NAME=100
```

---

## 🗂️ Layout of the repo

| Path | What's in it |
|---|---|
| `app.rb` | The whole application — the five drawings' routes, layout picking, route-name normalisation |
| `views/layout-{3,8,28}.erb` | Sticker templates, one per density |
| `views/scheme.erb` | The full network map |
| `views/line.erb` | The in-vehicle line diagram |
| `views/{header,footer,fonts}.erb` | Shared partials, including the base64 font blobs |
| `public/icons/` | 148 hand-made SVGs — 141 route badges (`t25.svg`, `47a.svg`, …) plus the vehicle glyphs |
| `eng_names.rb` | Fallback English stop names, for a stop the API has no translation for |
| `spec/` | RSpec suite |

### 🔤 Route name normalisation

Route names arrive in Cyrillic and have to map onto icon filenames. `А03` → `a03` → `a3` → `3` → `3a.svg`; `Т25` → `t25.svg`; `Аеропорт` → `airport.svg`. The rules live in `normalize_route_name`, and every route the API currently serves resolves to a real file. `?only=`/`?add=`/`?remove=` match on the same normalised name.

---

## 📜 License

[MIT](LICENSE).

Two things in this repo are **not** covered by that, because they were never mine to relicense:

- 🗺️ The network map in `views/scheme.erb` is © Єгор Каліберда, 2026 ([kaliberda.com](https://www.kaliberda.com)), as credited in the artwork itself.
- 🔠 The embedded Myriad Pro fonts in `public/fonts/` are Adobe's, under their own license.
