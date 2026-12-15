import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const WeatherlyApp());

const bg = Color(0xFF07152B);
const cardColor = Color(0xFF12274D);
const accent = Color(0xFFB69CFF);
const muted = Color(0xFFB8C2D9);
const _wd = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// ───────────────────────── MODELS ─────────────────────────

class Place {
  final String name;
  final double lat, lon;
  const Place(this.name, this.lat, this.lon);
  Map<String, dynamic> toJson() => {'n': name, 'a': lat, 'o': lon};
  factory Place.fromJson(Map<String, dynamic> j) =>
      Place(j['n'], (j['a'] as num).toDouble(), (j['o'] as num).toDouble());
}

class Hour {
  final DateTime t;
  final double temp;
  final int code;
  Hour(this.t, this.temp, this.code);
}

class Day {
  final DateTime d;
  final int code;
  final double hi, lo, rain, wind;
  Day(this.d, this.code, this.hi, this.lo, this.rain, this.wind);
}

double _n(dynamic v) => (v as num?)?.toDouble() ?? 0;

class Weather {
  final double temp, feels, wind;
  final int humidity, code;
  final List<Hour> hours;
  final List<Day> days;
  Weather(this.temp, this.feels, this.wind, this.humidity, this.code, this.hours, this.days);

  // Calls the free Open-Meteo API (no API key needed) and converts JSON to objects.
  static Future<Weather> fetch(Place p) async {
    final url = Uri.parse(
        'https://api.open-meteo.com/v1/forecast?latitude=${p.lat}&longitude=${p.lon}'
        '&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m'
        '&hourly=temperature_2m,weather_code'
        '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,wind_speed_10m_max'
        '&timezone=auto&forecast_days=7');
    final r = await http.get(url).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('Server error ${r.statusCode}');
    final j = jsonDecode(r.body);
    final c = j['current'], h = j['hourly'], d = j['daily'];

    final now = DateTime.parse(c['time']);
    final from = DateTime(now.year, now.month, now.day, now.hour);
    final times = (h['time'] as List).map((e) => DateTime.parse(e)).toList();
    var start = times.indexWhere((t) => !t.isBefore(from));
    if (start < 0) start = 0;
    final hours = [
      for (var i = start; i < start + 24 && i < times.length; i++)
        Hour(times[i], _n(h['temperature_2m'][i]), h['weather_code'][i] as int)
    ];
    final days = [
      for (var i = 0; i < (d['time'] as List).length; i++)
        Day(DateTime.parse(d['time'][i]), d['weather_code'][i] as int, _n(d['temperature_2m_max'][i]),
            _n(d['temperature_2m_min'][i]), _n(d['precipitation_probability_max'][i]), _n(d['wind_speed_10m_max'][i]))
    ];
    return Weather(_n(c['temperature_2m']), _n(c['apparent_temperature']), _n(c['wind_speed_10m']),
        _n(c['relative_humidity_2m']).round(), c['weather_code'] as int, hours, days);
  }
}

// Converts the API's WMO weather code into text and an icon.
String describe(int c) {
  if (c == 0) return 'Clear sky';
  if (c <= 2) return 'Partly cloudy';
  if (c == 3) return 'Overcast';
  if (c == 45 || c == 48) return 'Fog';
  if (c >= 51 && c <= 57) return 'Drizzle';
  if (c == 61) return 'Light rain';
  if (c >= 62 && c <= 67) return 'Rain';
  if (c >= 71 && c <= 77) return 'Snow';
  if (c >= 80 && c <= 82) return 'Rain showers';
  if (c >= 85 && c <= 86) return 'Snow showers';
  if (c >= 95) return 'Thunderstorm';
  return 'Cloudy';
}

IconData iconFor(int c) {
  if (c == 0) return Icons.wb_sunny_rounded;
  if (c <= 3) return Icons.cloud_rounded;
  if (c == 45 || c == 48) return Icons.blur_on_rounded;
  if (c >= 51 && c <= 57) return Icons.grain_rounded;
  if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return Icons.water_drop_rounded;
  if ((c >= 71 && c <= 77) || (c >= 85 && c <= 86)) return Icons.ac_unit_rounded;
  if (c >= 95) return Icons.thunderstorm_rounded;
  return Icons.cloud_rounded;
}

String hourLabel(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h${t.hour < 12 ? 'AM' : 'PM'}';
}

String dateLabel(DateTime d) => '${_wd[d.weekday - 1].substring(0, 3)}, ${d.day} ${_mo[d.month - 1]}';

// ───────────────────────── APP + SHELL ─────────────────────────

class WeatherlyApp extends StatelessWidget {
  const WeatherlyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Weatherly',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: bg,
          colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark),
        ),
        home: const Shell(),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  Place place = const Place('Bardoli', 21.1167, 73.1167); // fallback until GPS works
  List<Place> saved = [];
  SharedPreferences? prefs;
  late Future<Weather> future = Weather.fetch(place);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    prefs = await SharedPreferences.getInstance();
    final raw = prefs!.getStringList('saved') ?? [];
    setState(() => saved = raw.map((e) => Place.fromJson(jsonDecode(e))).toList());
    _gps(silent: true);
  }

  void _setPlace(Place p) => setState(() {
        place = p;
        future = Weather.fetch(p);
      });

  Future<void> _gps({bool silent = false}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw 'Turn on GPS';
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw 'Location permission denied';
      }
      final pos = await Geolocator.getCurrentPosition();
      _setPlace(Place('Your location', pos.latitude, pos.longitude));
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  void _persist() => prefs?.setStringList('saved', saved.map((e) => jsonEncode(e.toJson())).toList());

  void _add(Place p) {
    if (saved.any((s) => s.name == p.name)) return;
    setState(() => saved.add(p));
    _persist();
  }

  void _remove(Place p) {
    setState(() => saved.remove(p));
    _persist();
  }

  // Shows a loader / error / data depending on the state of the API call.
  Widget _async(Widget Function(Weather) build) => FutureBuilder<Weather>(
        future: future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('Weather not available.\n${s.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => _setPlace(place), child: const Text('Retry')),
                ]),
              ),
            );
          }
          return build(s.data!);
        },
      );

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _async((w) => TodayPage(place: place, w: w, onGps: _gps)),
      _async((w) => ForecastPage(w: w)),
      SavedPage(
        saved: saved,
        onOpen: (p) {
          _setPlace(p);
          setState(() => tab = 0);
        },
        onAdd: _add,
        onDelete: _remove,
      ),
      _async((w) => AlertsPage(w: w)),
    ];
    return Scaffold(
      body: SafeArea(child: pages[tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.calendar_month_rounded), label: 'Forecast'),
          NavigationDestination(icon: Icon(Icons.bookmark_rounded), label: 'Saved'),
          NavigationDestination(icon: Icon(Icons.notifications_rounded), label: 'Alerts'),
        ],
      ),
    );
  }
}

// ───────────────────────── SHARED WIDGETS ─────────────────────────

class Heading extends StatelessWidget {
  final String text;
  const Heading(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 14),
        child: Text(text, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      );
}

class Tile extends StatelessWidget {
  final IconData icon;
  final String label, value;
  const Tile(this.icon, this.label, this.value, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(28)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: accent),
          const Spacer(),
          Text(label, style: const TextStyle(color: muted)),
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        ]),
      );
}

// ───────────────────────── TODAY ─────────────────────────

class TodayPage extends StatelessWidget {
  final Place place;
  final Weather w;
  final VoidCallback onGps;
  const TodayPage({super.key, required this.place, required this.w, required this.onGps});

  @override
  Widget build(BuildContext context) {
    final hr = DateTime.now().hour;
    final greeting = hr < 12 ? 'Good morning' : (hr < 17 ? 'Good afternoon' : 'Good evening');
    final today = w.days.first;
    return ListView(padding: const EdgeInsets.fromLTRB(24, 24, 24, 24), children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(greeting, style: const TextStyle(fontSize: 18, color: muted)),
            const Text('Weatherly', style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
          ]),
        ),
        IconButton(onPressed: onGps, iconSize: 32, icon: const Icon(Icons.my_location_rounded)),
      ]),
      const SizedBox(height: 24),
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(36),
          gradient: const LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3F7FD0), Color(0xFF63C5D9)]),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.location_on_rounded, color: Colors.white70),
            const SizedBox(width: 8),
            Expanded(child: Text(place.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
            Text(dateLabel(DateTime.now()), style: const TextStyle(color: Colors.white70)),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${w.temp.round()}°', style: const TextStyle(fontSize: 96, fontWeight: FontWeight.w200)),
            Icon(iconFor(w.code), size: 90, color: Colors.white),
          ]),
          Text(describe(w.code), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('Feels like ${w.feels.round()}°  •  H ${today.hi.round()}°  •  L ${today.lo.round()}°',
              style: const TextStyle(color: Colors.white70, fontSize: 16)),
        ]),
      ),
      const Heading('Next 24 hours'),
      SizedBox(
        height: 140,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: w.hours.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) {
            final h = w.hours[i];
            return Container(
              width: 80,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: Colors.white24),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(hourLabel(h.t), style: const TextStyle(color: muted)),
                Icon(iconFor(h.code), color: accent),
                Text('${h.temp.round()}°', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ]),
            );
          },
        ),
      ),
      const Heading('Weather insights'),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
        childAspectRatio: 1.4,
        children: [
          Tile(Icons.water_drop_outlined, 'Humidity', '${w.humidity}%'),
          Tile(Icons.air_rounded, 'Wind', '${w.wind.round()} km/h'),
          Tile(Icons.umbrella_rounded, 'Rain chance', '${today.rain.round()}%'),
          Tile(Icons.thermostat_rounded, 'Feels like', '${w.feels.round()}°'),
        ],
      ),
    ]);
  }
}

// ───────────────────────── FORECAST ─────────────────────────

class ForecastPage extends StatelessWidget {
  final Weather w;
  const ForecastPage({super.key, required this.w});

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        const Text('Forecast', style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Your week at a glance', style: TextStyle(fontSize: 18, color: muted)),
        const SizedBox(height: 20),
        for (final d in w.days)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: Colors.white12),
            ),
            child: Row(children: [
              Icon(iconFor(d.code), color: accent, size: 34),
              const SizedBox(width: 20),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_wd[d.d.weekday - 1], style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  Text(describe(d.code), style: const TextStyle(fontSize: 18, color: muted)),
                ]),
              ),
              Text('${d.hi.round()}° / ${d.lo.round()}°', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ]),
          ),
      ]);
}

// ───────────────────────── SAVED ─────────────────────────

class SavedPage extends StatelessWidget {
  final List<Place> saved;
  final ValueChanged<Place> onOpen, onAdd, onDelete;
  const SavedPage({super.key, required this.saved, required this.onOpen, required this.onAdd, required this.onDelete});

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(24), children: [
        const Text('Saved', style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Your favourite places', style: TextStyle(fontSize: 18, color: muted)),
        const SizedBox(height: 20),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add a place'),
          onPressed: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: cardColor,
            builder: (_) => SearchSheet(onPick: onAdd),
          ),
        ),
        const SizedBox(height: 16),
        if (saved.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: Text('No saved places yet', style: TextStyle(color: muted))),
          ),
        for (final p in saved)
          Card(
            color: cardColor,
            child: ListTile(
              leading: const Icon(Icons.location_city_rounded, color: accent),
              title: Text(p.name),
              onTap: () => onOpen(p),
              trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => onDelete(p)),
            ),
          ),
      ]);
}

class SearchSheet extends StatefulWidget {
  final ValueChanged<Place> onPick;
  const SearchSheet({super.key, required this.onPick});
  @override
  State<SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<SearchSheet> {
  final ctrl = TextEditingController();
  List<Place> results = [];
  bool busy = false;
  String? err;

  // Uses Open-Meteo's free geocoding API to turn a city name into coordinates.
  Future<void> _search() async {
    if (ctrl.text.trim().isEmpty) return;
    setState(() {
      busy = true;
      err = null;
    });
    try {
      final r = await http.get(Uri.parse(
          'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(ctrl.text.trim())}&count=6'));
      final list = (jsonDecode(r.body)['results'] as List?) ?? [];
      results = [
        for (final e in list)
          Place('${e['name']}${e['admin1'] != null ? ', ${e['admin1']}' : ''}', (e['latitude'] as num).toDouble(),
              (e['longitude'] as num).toDouble())
      ];
      if (results.isEmpty) err = 'No places found';
    } catch (_) {
      err = 'Search failed. Check your internet.';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: ctrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Search a city',
              suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), onPressed: _search),
            ),
          ),
          if (busy) const Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
          if (err != null) Padding(padding: const EdgeInsets.all(16), child: Text(err!)),
          for (final p in results)
            ListTile(
              title: Text(p.name),
              onTap: () {
                widget.onPick(p);
                Navigator.pop(context);
              },
            ),
        ]),
      );
}

// ───────────────────────── ALERTS ─────────────────────────

class AlertsPage extends StatelessWidget {
  final Weather w;
  const AlertsPage({super.key, required this.w});

  // Builds simple alerts from the forecast numbers.
  List<(IconData, String, String)> _alerts() {
    final out = <(IconData, String, String)>[];
    for (final d in w.days) {
      final day = _wd[d.d.weekday - 1];
      if (d.rain >= 60 || (d.code >= 61 && d.code <= 82)) {
        out.add((Icons.umbrella_rounded, 'Rain on $day', '${describe(d.code)}, ${d.rain.round()}% chance. Carry an umbrella.'));
      }
      if (d.hi >= 35) out.add((Icons.local_fire_department_rounded, 'Heat on $day', 'High of ${d.hi.round()}°. Stay hydrated.'));
      if (d.lo <= 5) out.add((Icons.ac_unit_rounded, 'Cold on $day', 'Low of ${d.lo.round()}°. Dress warmly.'));
      if (d.wind >= 40) out.add((Icons.air_rounded, 'Strong wind on $day', 'Up to ${d.wind.round()} km/h.'));
      if (d.code >= 95) out.add((Icons.thunderstorm_rounded, 'Thunderstorm on $day', 'Avoid open areas.'));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final alerts = _alerts();
    return ListView(padding: const EdgeInsets.all(24), children: [
      const Text('Alerts', style: TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('Heads-up for the week', style: TextStyle(fontSize: 18, color: muted)),
      const SizedBox(height: 20),
      if (alerts.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 40),
          child: Center(child: Text('No alerts this week', style: TextStyle(color: muted))),
        ),
      for (final a in alerts)
        Card(
          color: cardColor,
          child: ListTile(leading: Icon(a.$1, color: accent), title: Text(a.$2), subtitle: Text(a.$3)),
        ),
    ]);
  }
}
