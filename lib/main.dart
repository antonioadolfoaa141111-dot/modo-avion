import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ModoAvionApp());
}

enum WeatherType { despejado, nublado, lluvioso }

enum TimeOfDayPhase { amanecer, dia, atardecer, noche }

class FlightRoute {
  final int minutes;
  final String origin;
  final String originCode;
  final String destination;
  final String destCode;

  const FlightRoute({
    required this.minutes,
    required this.origin,
    required this.originCode,
    required this.destination,
    required this.destCode,
  });

  String get label => '$originCode → $destCode';
  String get fullLabel => '$origin → $destination';
}

const List<FlightRoute> kFlightRoutes = [
  FlightRoute(minutes: 15, origin: 'Barquisimeto', originCode: 'BRM', destination: 'Valencia', destCode: 'VLN'),
  FlightRoute(minutes: 30, origin: 'Caracas', originCode: 'CCS', destination: 'Margarita', destCode: 'PMV'),
  FlightRoute(minutes: 45, origin: 'Caracas', originCode: 'CCS', destination: 'Maracaibo', destCode: 'MAR'),
  FlightRoute(minutes: 60, origin: 'Caracas', originCode: 'CCS', destination: 'Curazao', destCode: 'CUR'),
  FlightRoute(minutes: 90, origin: 'Bogotá', originCode: 'BOG', destination: 'Quito', destCode: 'UIO'),
  FlightRoute(minutes: 120, origin: 'Caracas', originCode: 'CCS', destination: 'Panamá', destCode: 'PTY'),
];

TimeOfDayPhase getCurrentPhase() {
  final hour = DateTime.now().hour;
  if (hour >= 5 && hour < 8) return TimeOfDayPhase.amanecer;
  if (hour >= 8 && hour < 17) return TimeOfDayPhase.dia;
  if (hour >= 17 && hour < 20) return TimeOfDayPhase.atardecer;
  return TimeOfDayPhase.noche;
}

class ModoAvionApp extends StatelessWidget {
  const ModoAvionApp({super.key});

  @override
  Widget build(BuildContext context) {
    final phase = getCurrentPhase();
    final isDark = phase == TimeOfDayPhase.noche || phase == TimeOfDayPhase.atardecer;

    return MaterialApp(
      title: 'Modo Avión',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: isDark ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: isDark
            ? const Color(0xFF10141A)
            : const Color(0xFFF3F5F7),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3E6B89),
          brightness: isDark ? Brightness.dark : Brightness.light,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.modoavion/blocker');

  int _selectedRouteIndex = 0;
  WeatherType _weather = WeatherType.despejado;
  List> _installedApps = [];
  final Set<String> _selectedPackages = {};
  bool _hasUsagePerm = false;
  bool _hasOverlayPerm = false;
  bool _loadingApps = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
      _checkIfAlreadyFlying();
    }
  }

  Future<void> _initData() async {
    await _checkPermissions();
    await _loadApps();
    await _checkIfAlreadyFlying();
  }

  Future<void> _checkPermissions() async {
    try {
      final res = await _channel.invokeMethod('checkPermissions');
      if (mounted && res != null) {
        setState(() {
          _hasUsagePerm = res['usage'] == true;
          _hasOverlayPerm = res['overlay'] == true;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadApps() async {
    try {
      final res = await _channel.invokeMethod<List>('getInstalledApps');
      if (mounted && res != null) {
        setState(() {
          _installedApps = res
              .map((e) => {
                    'name': (e['name'] ?? '').toString(),
                    'package': (e['package'] ?? '').toString(),
                  })
              .toList();
          _loadingApps = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingApps = false);
    }
  }

  Future<void> _checkIfAlreadyFlying() async {
    try {
      final state = await _channel.invokeMethod('getFlightState');
      if (mounted && state != null && state['active'] == true) {
        final remaining = (state['remainingMillis'] as num?)?.toInt() ?? 0;
        final routeStr = (state['route'] ?? 'En vuelo').toString();
        final weatherStr = (state['weather'] ?? 'despejado').toString();
        final w = WeatherType.values.firstWhere(
          (e) => e.name == weatherStr,
          orElse: () => WeatherType.despejado,
        );
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => FlightWindowScreen(
              routeTitle: routeStr,
              totalDurationMillis: remaining,
              weather: w,
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _startFlight() async {
    if (!_hasUsagePerm || !_hasOverlayPerm) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Activa los dos permisos primero para poder bloquear apps.')),
      );
      return;
    }
    if (_selectedPackages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Elige al menos una aplicación para bloquear.')),
      );
      return;
    }

    final route = kFlightRoutes[_selectedRouteIndex];
    final durationMillis = route.minutes * 60 * 1000;

    await _channel.invokeMethod('startFlight', {
      'blockedApps': _selectedPackages.toList(),
      'durationMillis': durationMillis,
      'route': route.fullLabel,
      'weather': _weather.name,
    });

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => FlightWindowScreen(
          routeTitle: route.fullLabel,
          totalDurationMillis: durationMillis,
          weather: _weather,
        ),
      ),
    );
  }

  void _openAppSelector() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.75,
              maxChildSize: 0.92,
              builder: (_, scrollController) {
                return Column(
                  children: [
                    const SizedBox(height: 12),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade500,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Apps a bloquear',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Listo'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _loadingApps
                          ? const Center(child: CircularProgressIndicator())
                          : ListView.builder(
                              controller: scrollController,
                              itemCount: _installedApps.length,
                              itemBuilder: (_, i) {
                                final app = _installedApps[i];
                                final pkg = app['package']!;
                                final checked = _selectedPackages.contains(pkg);
                                return CheckboxListTile(
                                  title: Text(app['name']!),
                                  subtitle: Text(
                                    pkg,
                                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                                  ),
                                  value: checked,
                                  onChanged: (val) {
                                    setModalState(() {
                                      if (val == true) {
                                        _selectedPackages.add(pkg);
                                      } else {
                                        _selectedPackages.remove(pkg);
                                      }
                                    });
                                    setState(() {});
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final route = kFlightRoutes[_selectedRouteIndex];
    final phase = getCurrentPhase();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1A2029) : Colors.white;

    String phaseLabel = switch (phase) {
      TimeOfDayPhase.amanecer => 'Amanecer',
      TimeOfDayPhase.dia => 'Día',
      TimeOfDayPhase.atardecer => 'Atardecer',
      TimeOfDayPhase.noche => 'Noche',
    };

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Modo Avión',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'Prepara tu vuelo de enfoque',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    phaseLabel,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            if (!_hasUsagePerm || !_hasOverlayPerm)
              Container(
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.amber.shade700.withAlpha(120)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Permisos necesarios',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Actívalos una sola vez para que la ventanilla pueda cubrir tus apps distraídas.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (!_hasUsagePerm)
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _channel.invokeMethod('requestUsagePermission'),
                              child: const Text('Acceso de uso'),
                            ),
                          ),
                        if (!_hasUsagePerm && !_hasOverlayPerm) const SizedBox(width: 10),
                        if (!_hasOverlayPerm)
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _channel.invokeMethod('requestOverlayPermission'),
                              child: const Text('Mostrar encima'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

            // Tarjeta de vuelo seleccionado
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('RUTA Y DURACIÓN', style: TextStyle(fontSize: 12, letterSpacing: 1.1, color: Colors.grey)),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(route.originCode, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                          Text(route.origin, style: const TextStyle(fontSize: 13, color: Colors.grey)),
                        ],
                      ),
                      Column(
                        children: [
                          const Icon(Icons.flight_takeoff, size: 24),
                          const SizedBox(height: 4),
                          Text('${route.minutes} min', style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(route.destCode, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                          Text(route.destination, style: const TextStyle(fontSize: 13, color: Colors.grey)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Slider(
                    value: _selectedRouteIndex.toDouble(),
                    min: 0,
                    max: (kFlightRoutes.length - 1).toDouble(),
                    divisions: kFlightRoutes.length - 1,
                    onChanged: (v) => setState(() => _selectedRouteIndex = v.round()),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Clima
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('CLIMA DEL VUELO', style: TextStyle(fontSize: 12, letterSpacing: 1.1, color: Colors.grey)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _weatherChip('Despejado', Icons.wb_sunny_outlined, WeatherType.despejado),
                      const SizedBox(width: 8),
                      _weatherChip('Nublado', Icons.cloud_outlined, WeatherType.nublado),
                      const SizedBox(width: 8),
                      _weatherChip('Lluvioso', Icons.grain, WeatherType.lluvioso),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Selector de apps
            InkWell(
              onTap: _openAppSelector,
              borderRadius: BorderRadius.circular(22),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('APLICACIONES BLOQUEADAS', style: TextStyle(fontSize: 12, letterSpacing: 1.1, color: Colors.grey)),
                        const SizedBox(height: 6),
                        Text(
                          _selectedPackages.isEmpty
                              ? 'Toca para elegir apps'
                              : '${_selectedPackages.length} app(s) bloqueada(s)',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 28),

            SizedBox(
              height: 56,
              child: FilledButton.icon(
                onPressed: _startFlight,
                icon: const Icon(Icons.airplanemode_active),
                label: const Text('Despegar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _weatherChip(String label, IconData icon, WeatherType type) {
    final selected = _weather == type;
    return Expanded(
      child: ChoiceChip(
        label: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _weather = type),
        padding: const EdgeInsets.symmetric(vertical: 10),
      ),
    );
  }
}

class FlightWindowScreen extends StatefulWidget {
  final String routeTitle;
  final int totalDurationMillis;
  final WeatherType weather;

  const FlightWindowScreen({
    super.key,
    required this.routeTitle,
    required this.totalDurationMillis,
    required this.weather,
  });

  @override
  State<FlightWindowScreen> createState() => _FlightWindowScreenState();
}

class _FlightWindowScreenState extends State<FlightWindowScreen>
    with SingleTickerProviderStateMixin {
  static const _channel = MethodChannel('com.modoavion/blocker');

  late AnimationController _skyController;
  late Timer _countdownTimer;
  late int _remainingSeconds;
  late int _totalSeconds;

  // Botón de aterrizaje de emergencia (mantener 5 segundos)
  Timer? _emergencyTimer;
  double _emergencyProgress = 0.0;

  @override
  void initState() {
    super.initState();
    _totalSeconds = (widget.totalDurationMillis / 1000).ceil().clamp(1, 999999);
    _remainingSeconds = _totalSeconds;

    _skyController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    )..repeat();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_remainingSeconds <= 1) {
        _finishFlight();
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  @override
  void dispose() {
    _skyController.dispose();
    _countdownTimer.cancel();
    _emergencyTimer?.cancel();
    super.dispose();
  }

  Future<void> _finishFlight() async {
    _countdownTimer.cancel();
    await _channel.invokeMethod('stopFlight');
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  void _startEmergencyHold() {
    _emergencyTimer?.cancel();
    _emergencyTimer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      if (!mounted) return;
      setState(() {
        _emergencyProgress += 0.01; // 5 segundos exactos (100 * 50ms)
      });
      if (_emergencyProgress >= 1.0) {
        t.cancel();
        _finishFlight();
      }
    });
  }

  void _cancelEmergencyHold() {
    _emergencyTimer?.cancel();
    if (mounted) setState(() => _emergencyProgress = 0.0);
  }

  String _formatTime(int totalSec) {
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final phase = getCurrentPhase();
    final isNight = phase == TimeOfDayPhase.noche;
    final cabinColor = isNight ? const Color(0xFF14181F) : const Color(0xFFDCDFE3);
    final frameColor = isNight ? const Color(0xFF232933) : const Color(0xFFECEFF2);
    final textColor = isNight ? Colors.white : const Color(0xFF1C2229);

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: cabinColor,
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 18),
              Text(
                widget.routeTitle,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Faltan ${_formatTime(_remainingSeconds)} para aterrizar',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 24),

              // Ventanilla del avión
              Expanded(
                child: Center(
                  child: Container(
                    width: 280,
                    height: 410,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: frameColor,
                      borderRadius: BorderRadius.circular(140),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(isNight ? 130 : 45),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(126),
                      child: AnimatedBuilder(
                        animation: _skyController,
                        builder: (_, __) {
                          return CustomPaint(
                            painter: AirplaneWindowPainter(
                              progress: _skyController.value,
                              phase: phase,
                              weather: widget.weather,
                            ),
                            size: Size.infinite,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),
              Text(
                'Abrocha tu cinturón y sigue enfocado.',
                style: TextStyle(fontSize: 13, color: textColor.withAlpha(170)),
              ),
              const SizedBox(height: 18),

              // Botón discreto de aterrizaje de emergencia
              GestureDetector(
                onTapDown: (_) => _startEmergencyHold(),
                onTapUp: (_) => _cancelEmergencyHold(),
                onTapCancel: _cancelEmergencyHold,
                child: Container(
                  width: 240,
                  height: 46,
                  decoration: BoxDecoration(
                    color: textColor.withAlpha(20),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _emergencyProgress.clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.red.shade400.withAlpha(150),
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        _emergencyProgress > 0
                            ? 'Mantén presionado...'
                            : 'Aterrizaje de emergencia (5s)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: textColor.withAlpha(200),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class AirplaneWindowPainter extends CustomPainter {
  final double progress;
  final TimeOfDayPhase phase;
  final WeatherType weather;

  AirplaneWindowPainter({
    required this.progress,
    required this.phase,
    required this.weather,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Cielo realista según la hora y el clima
    final List<Color> skyColors = _getSkyColors();
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: skyColors,
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), skyPaint);

    // 2. Estrellas y luna si es de noche
    if (phase == TimeOfDayPhase.noche) {
      _drawNightSky(canvas, size);
    }

    // 3. Nubes en movimiento suave
    _drawClouds(canvas, size);

    // 4. Gotas de lluvia resbalando por el vidrio
    if (weather == WeatherType.lluvioso) {
      _drawRain(canvas, size);
    }

    // 5. Reflejo sutil del vidrio interior
    final glassPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color.fromRGBO(255, 255, 255, 0.14),
          const Color.fromRGBO(255, 255, 255, 0.0),
          const Color.fromRGBO(0, 0, 0, 0.15),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), glassPaint);
  }

  List<Color> _getSkyColors() {
    if (weather == WeatherType.lluvioso) {
      if (phase == TimeOfDayPhase.noche) {
        return [const Color(0xFF0A0F18), const Color(0xFF1A2230)];
      }
      return [const Color(0xFF53606E), const Color(0xFF83919F)];
    }

    if (weather == WeatherType.nublado) {
      if (phase == TimeOfDayPhase.noche) {
        return [const Color(0xFF0D1420), const Color(0xFF212B3B)];
      }
      return [const Color(0xFF7B8E9F), const Color(0xFFB5C3CE)];
    }

    // Despejado según hora real
    return switch (phase) {
      TimeOfDayPhase.amanecer => [
          const Color(0xFF3A5A8C),
          const Color(0xFFD68D6A),
          const Color(0xFFF3CFA2),
        ],
      TimeOfDayPhase.dia => [
          const Color(0xFF3A7BD5),
          const Color(0xFF7FB3E6),
          const Color(0xFFD4E9F7),
        ],
      TimeOfDayPhase.atardecer => [
          const Color(0xFF243B6B),
          const Color(0xFFC46D5E),
          const Color(0xFFE9A86C),
        ],
      TimeOfDayPhase.noche => [
          const Color(0xFF060B16),
          const Color(0xFF101C33),
          const Color(0xFF1B2B47),
        ],
    };
  }

  void _drawNightSky(Canvas canvas, Size size) {
    final rng = Random(42);
    final starOpacity = weather == WeatherType.despejado ? 0.85 : 0.25;

    for (int i = 0; i < 45; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height * 0.65;
      final radius = 0.6 + rng.nextDouble() * 1.1;
      final twinkle = 0.55 + 0.45 * sin((progress * 2 * pi * 2) + i);
      final paint = Paint()
        ..color = Color.fromRGBO(255, 255, 245, starOpacity * twinkle);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }

    if (weather == WeatherType.despejado) {
      final moonCenter = Offset(size.width * 0.72, size.height * 0.22);
      canvas.drawCircle(
        moonCenter,
        18,
        Paint()..color = const Color.fromRGBO(245, 243, 228, 0.92),
      );
      canvas.drawCircle(
        Offset(moonCenter.dx + 6, moonCenter.dy - 4),
        16,
        Paint()..color = const Color(0xFF0D172B),
      );
    }
  }

  void _drawClouds(Canvas canvas, Size size) {
    final count = weather == WeatherType.despejado ? 4 : 8;
    final cloudBase = phase == TimeOfDayPhase.noche
        ? const Color.fromRGBO(160, 175, 195, 0.16)
        : (weather == WeatherType.lluvioso
            ? const Color.fromRGBO(205, 212, 220, 0.45)
            : const Color.fromRGBO(255, 255, 255, 0.62));

    final paint = Paint()..color = cloudBase;
    for (int i = 0; i < count; i++) {
      final speed = 1.0 + (i % 3) * 0.35;
      final x = ((progress * speed * (size.width + 180) + i * 95) % (size.width + 180)) - 90;
      final y = size.height * (0.52 + (i % 4) * 0.11);
      final w = 90.0 + (i % 3) * 35;
      final h = 28.0 + (i % 2) * 14;

      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: w, height: h), paint);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x + w * 0.2, y - h * 0.25), width: w * 0.7, height: h * 0.8),
        paint,
      );
    }
  }

  void _drawRain(Canvas canvas, Size size) {
    final rng = Random(7);
    final dropPaint = Paint()
      ..color = const Color.fromRGBO(230, 242, 255, 0.45)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 42; i++) {
      final startX = rng.nextDouble() * size.width;
      final speed = 3.0 + rng.nextDouble() * 3.0;
      final y = ((progress * speed * size.height + rng.nextDouble() * size.height) % (size.height + 20)) - 10;
      canvas.drawLine(Offset(startX, y), Offset(startX - 3, y + 12), dropPaint);
    }
  }

  @override
  bool shouldRepaint(covariant AirplaneWindowPainter oldDelegate) => true;
}
