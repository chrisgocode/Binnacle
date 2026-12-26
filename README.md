# Binnacle

A car dashboard for iPad and iPhone. SwiftUI, iOS 17 or later, no third-party packages.

![The map on an iPad](Screenshots/ipad-map.png)

## Run it

1. Open `Binnacle.xcodeproj` in Xcode and pick your iPad or iPhone.
2. Under Signing & Capabilities, check the team and press Run. If the bundle ID is taken, change `app.binnacle.dash`.
3. No car needed: tap **Watch a demo drive first**.

## Set up

- **iPad without GPS:** on the iPad, Settings > Receive from an iPhone. Type its code into Settings on the iPhone. Both need the same Wi-Fi or the iPhone's hotspot.
- **OBD-II:** Bluetooth LE or Wi-Fi ELM327-type adapters. Classic-Bluetooth-only adapters can't talk to iOS apps.
- **Spotify:** needs Premium and your own free Client ID. The Music screen walks through it. Redirect URI: `binnacle-spotify://callback`. Personal keys allow up to five users.
- **Apple Music:** library and playback work once allowed. Catalogue search also needs the MusicKit service switched on for the bundle ID at developer.apple.com.

- **Speed limits and lanes:** the app asks the first time you press Start. Change it in Settings > Speed limits and lanes.

## Speed limits and lanes

Apple Maps gives apps a route but not its limits or lanes. So the app sends the route's shape to a [Valhalla](https://github.com/valhalla/valhalla) server, which matches it to OpenStreetMap and returns both. Two requests per stretch: `trace_attributes` for limits and `trace_route` for lanes. `RoadDataClient` talks to the server, `RoadGuide` places the answers along the route, and `RoadInfo` picks what to show now.

Coverage depends on what volunteers have mapped. Limits are common and turn lanes are patchy. When nothing is known, nothing is shown.

The default is FOSSGIS's free public server, which asks for [at most one request a second and no heavy use](https://routing.openstreetmap.de/about.html). That suits personal use. Before you release the app, run your own Valhalla or use a hosted one, and change `RoadDataClient.publicServer`. Any Valhalla address also works in Settings.

## Traffic

Apple's travel times include traffic. While you navigate, `TrafficCheck` asks again about every three minutes and corrects the arrival time. When another way saves at least 3 minutes, or 5% of a long trip up to 10 minutes, the app offers it. It never switches by itself. After a no, it stays quiet for 20 minutes unless the saving grows by 3 minutes.

`TrafficWatch` decides when to check and backs off without a connection. A turnoff that is still far away is checked again closer by. The demo drive doesn't check.

## Alerts

Each alert can be a voice, a tone or off, in Settings > Alerts. The speaker button on the map silences alerts and directions together. A phone that is linked to a dashboard leaves the alerts to the dashboard.

- **Cameras, speed bumps and rail crossings** come from OpenStreetMap through an [Overpass](https://overpass-api.de) server. `HazardClient` asks for one map square at a time and keeps each for two weeks. `HazardWatch` picks what is on your route, or straight ahead without one, and going your way. Notice is 20 seconds for cameras, 15 for crossings and 10 for bumps. A row of bumps counts as one. Without a route the app can't see round bends, so a warning may come later.
- **Stop signs, yield signs and traffic lights** come in the same reply and are only drawn, never announced. `RoadMark` decides how far out each kind stays visible and joins the lights of one junction. While navigating, those off your route are small and faded. `MarkLayer` draws them, along with pins for cameras, bumps and crossings. OpenStreetMap misses some, so an empty junction doesn't mean there's no sign.
- **Countries that forbid camera warnings** are listed in `RoadHazards.withoutCameras`. There the app neither shows cameras nor asks for them. The list isn't legal advice: check it before you release the app.
- **Green light and moving traffic** need Road Vision. `LightColour` reads the lit lamp and `VisionWatch` decides. The light must have been red for two seconds and then green for one, with the car still standing.

The public Overpass server is shared and often busy. The app backs off by itself, but run your own or use a hosted one before you release.

## Dashcam

While Road Vision runs, `DashcamRecorder` writes a loop of 30-second files without sound. Saving joins the newest ones, prints the date, time and speed on them, and puts the clip in Photos. The files stay in the app, outside backups, and turning the dashcam off deletes them.

## Music sites while driving

The browser turns off when the car moves, except for the sites in `MusicSites`. Those keep their sound and lose video and the keyboard.

## The follow camera

`SmartCamera` holds every number: distance grows with speed, then the camera closes in and tips further towards the horizon before a turn. `RouteOverlays` draws the white arrow on the road. `RoadTests` checks the camera against distances measured from reference footage.

## Keeping it cool

Redrawing the map costs more than everything else together. `FrameLoop` sets the pace for the map and the 3D car: 60 frames a second while driving, 30 when the device is hot or in Low Power Mode, and next to nothing when parked. A map covered by another panel moves once every ten seconds, enough to keep the right streets loaded. The parked car turns once, then rests until you touch it or drive.

## Where things are

| Folder | What |
|---|---|
| `App` | Start-up and `AppModel`, which connects everything |
| `Core` | Settings, geometry, the drive data hub, demo drive |
| `Nav` | Route model, turn-by-turn, follow camera, map, lanes and limits along a route |
| `Link` | iPhone to iPad connection, encrypted with the pairing code |
| `OBD` | Adapter connection and decoding |
| `Car` | 3D car, built in code from surfaces |
| `Vision` | Camera object detection, traffic light colours |
| `Alerts` | What to warn about, when, and how it sounds |
| `Dashcam` | Recording, joining and saving clips |
| `Services` | Music, weather, road data, trips, timer |
| `UI` | Screens |

Format with `xcrun swift-format format -i -r Binnacle BinnacleTests`. The rules are in `.swift-format`.

## What leaves the device

- **Apple:** map, search and route requests.
- **Open-Meteo:** your position rounded to about 1 km. Its free tier is for non-commercial use.
- **The Valhalla server:** only if you turn on speed limits and lanes. It gets your route without the first and last 100 m, or your recent path when you drive without a route.
- **The Overpass server:** only if you turn on road signs and warnings. It gets the map square you're in, about 10 km wide, and its neighbours when you're near an edge. Apple is asked which country you're in.

Dashcam video never leaves the device unless you share it from Photos.

## Testing

`xcodebuild test -scheme Binnacle -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M5)'`

Voice directions and alert tones in a simulator play through the Mac. To silence them, tests included:

`xcrun simctl spawn <simulator id> defaults write -g BinnacleMute -bool YES`

Debug builds accept these launch arguments:

| Argument | Does |
|---|---|
| `-skipIntro YES` | Skips the welcome screen |
| `-demo YES` | Starts the demo drive |
| `-flat YES` | Starts the map in 2D |
| `-panel gauges` | Opens a panel |
| `-look night`, `-unitSystem metric` | Sets appearance and units |
| `-body suv`, `-paint 1D4F91` | Sets the car |
| `-roadData YES` | Turns speed limits and lanes on without asking |
| `-roadHazards YES` | Turns road signs and warnings on |
| `-goTo 40.6446,-73.7825` | Starts the slowest route there, to test the traffic check |
| `-obdHost 127.0.0.1` | Connects to a Wi-Fi adapter |
| `-hostCode ABCD2345 -linkPort 45999` | Receives, for linking two simulators |
| `-sendCode ABCD2345 -linkPort 45999` | Sends |

## License

MIT, see [LICENSE](LICENSE). The detection model and the bundled map data have their own licenses. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
