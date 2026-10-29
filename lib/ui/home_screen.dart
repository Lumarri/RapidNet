import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../capture/screen_capture.dart';
import '../cast_controller.dart';
import '../network/local_address.dart';
import 'remote_control_screen.dart';

const _accent = Color(0xFF61E3D5);
const _muted = Color(0xFF9AAEBB);
const _surface = Color(0xFF14232F);

enum _OrientationPreference { automatic, landscape, portrait }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});
  final CastController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  _OrientationPreference _orientation = _OrientationPreference.automatic;
  CastController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(c.refreshAddresses());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(c.refreshAddresses());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(SystemChrome.setPreferredOrientations([]));
    super.dispose();
  }

  Future<void> _setOrientation(_OrientationPreference value) async {
    await SystemChrome.setPreferredOrientations(switch (value) {
      _OrientationPreference.automatic => [],
      _OrientationPreference.landscape => [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ],
      _OrientationPreference.portrait => [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ],
    });
    if (mounted) setState(() => _orientation = value);
  }

  void _help() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tu celular es la conexión.',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 16),
              Text(
                'Comparte tus datos por punto de acceso Wi-Fi y conecta tu PC o televisor a esa red. Abre la dirección de RapidNet en su navegador. En la PC también puedes usar anclaje USB.',
              ),
              SizedBox(height: 20),
              Text(
                'Si la página no abre',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 8),
              Text(
                'Comprueba que la PC o TV siga conectada al celular y escribe la dirección completa con http:// y :8787. Prueba otra dirección de la lista y desactiva temporalmente la VPN.',
              ),
              SizedBox(height: 12),
              Text(
                'En Windows, ejecuta ipconfig: la “Puerta de enlace predeterminada” de la conexión compartida suele ser la dirección del celular. Ábrela como http://DIRECCIÓN:8787. Si el fabricante bloquea la conexión por hotspot, prueba anclaje USB.',
              ),
              SizedBox(height: 20),
              Text(
                'Sobre esta versión',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 8),
              Text(
                'Audio interno desde Android 10, con permiso de audio. Algunas apps bloquean la captura de imagen o sonido; las llamadas no se capturan. Mantén el celular desbloqueado; Android puede detener la captura al bloquearlo.',
              ),
              SizedBox(height: 12),
              Text(
                'Selecciona 30 fps para mayor fluidez o 15 fps para reducir el trabajo del celular. Los fps reales dependen del dispositivo, el receptor y la red. Para transmitir horizontal, gira el celular con autorrotación activa. En el receptor puedes usar Girar 90°; el menú de orientación de RapidNet ajusta la vista de esta app.',
              ),
              SizedBox(height: 12),
              Text(
                'El código cambia en cada sesión. Usa una red de confianza: la conexión local usa HTTP y no está cifrada. Al detener, los receptores se desconectan.',
                style: TextStyle(color: _muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _tvHelp() {
    final url = c.receiverUrl == null ? null : '${c.receiverUrl}/tv';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Icon(Icons.tv_rounded, color: _accent, size: 36),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                    tooltip: 'Cerrar guía de TV',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Tu celular, en tu televisor',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 18),
              const Text(
                '1. Conecta el televisor al hotspot de este celular.\n\n'
                '2. Inicia la transmisión en RapidNet y autoriza la captura.\n\n'
                '3. Abre el navegador de la TV y escribe la dirección del modo TV.\n\n'
                '4. Introduce el código de 8 dígitos con las flechas y OK del control.',
                style: TextStyle(height: 1.6),
              ),
              const SizedBox(height: 20),
              if (url != null) ...[
                SelectableText(
                  url,
                  style: const TextStyle(color: _accent, fontSize: 19),
                ),
                TextButton.icon(
                  onPressed: () => _copy(url),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copiar dirección para TV'),
                ),
              ] else
                const Text(
                  'Al iniciar la transmisión aparecerá aquí la dirección para TV.',
                  style: TextStyle(color: _accent),
                ),
              const SizedBox(height: 16),
              const Text(
                'OK muestra los controles. Atrás los muestra u oculta sin desconectar. Después de conectar, usa Usar celular como control para manejar RapidNet en la TV. La PC y la TV pueden conectarse a la misma sesión.',
                style: TextStyle(height: 1.5),
              ),
              const SizedBox(height: 16),
              const Text(
                'Requiere un navegador compatible en la TV. La compatibilidad y los fps dependen del modelo. Si tu TV no tiene navegador compatible, puedes mostrar el receptor de la PC conectándola a la TV por HDMI.',
                style: TextStyle(color: _muted, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _manualIp() async {
    final input = TextEditingController(text: c.selectedAddress);
    final form = GlobalKey<FormState>();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Dirección del celular'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'En la PC, ejecuta ipconfig y busca la puerta de enlace de la conexión al celular.',
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: input,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'IP local',
                  hintText: '192.168.43.1',
                ),
                validator: (value) =>
                    LocalAddress.isPrivateIpv4(value?.trim() ?? '')
                    ? null
                    : 'Ingresa una IPv4 local válida.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, input.text.trim());
              }
            },
            child: const Text('Usar dirección'),
          ),
        ],
      ),
    );
    if (value != null) c.useManualAddress(value);
    // The dialog keeps its exit transition alive after its result resolves.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    input.dispose();
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Dirección copiada'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final active = c.isStreaming;
      final duration =
          '${c.elapsed.inMinutes.toString().padLeft(2, '0')}:'
          '${(c.elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
      return Scaffold(
        appBar: AppBar(
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cast_rounded, color: _accent, size: 26),
              SizedBox(width: 10),
              Text(
                'RapidNet',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.8,
                ),
              ),
            ],
          ),
          actions: [
            PopupMenuButton<_OrientationPreference>(
              tooltip: 'Orientación de RapidNet',
              initialValue: _orientation,
              icon: const Icon(Icons.screen_rotation_rounded),
              onSelected: _setOrientation,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _OrientationPreference.automatic,
                  child: Text('Orientación automática'),
                ),
                PopupMenuItem(
                  value: _OrientationPreference.landscape,
                  child: Text('Horizontal'),
                ),
                PopupMenuItem(
                  value: _OrientationPreference.portrait,
                  child: Text('Vertical'),
                ),
              ],
            ),
            IconButton(
              onPressed: _help,
              icon: const Icon(Icons.help_outline_rounded),
              tooltip: 'Cómo conectar',
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
                children: [
                  const Text(
                    'De tu celular.\nA tu pantalla grande.',
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.1,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Comparte la pantalla usando el internet\nque tú mismo compartes.',
                    style: TextStyle(color: _muted, fontSize: 15, height: 1.55),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF173C40), Color(0xFF162833)],
                      ),
                      border: Border.all(color: _accent.withValues(alpha: .2)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Expanded(
                              child: Text(
                                'CONEXIÓN DIRECTA',
                                style: TextStyle(
                                  color: _accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.6,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            _StatusPill(
                              label: active
                                  ? 'En vivo'
                                  : c.isBusy
                                  ? 'Preparando'
                                  : 'En espera',
                              active: active,
                            ),
                          ],
                        ),
                        const SizedBox(height: 26),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: _Device(
                                icon: Icons.smartphone_rounded,
                                label: 'Tu celular',
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 24),
                              child: Icon(
                                Icons.wifi_tethering_rounded,
                                color: _accent,
                                size: 28,
                              ),
                            ),
                            Expanded(
                              child: _Device(
                                icon: Icons.tv_rounded,
                                label: 'PC o TV',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Text(
                          active
                              ? c.viewers > 0
                                    ? 'Tu pantalla ya está conectada'
                                    : 'Esperando a tu PC o TV'
                              : 'Tu punto de acceso es todo lo que necesitas',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFFB9D5D3),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  const _SectionLabel(
                    number: '01',
                    title: 'Comparte tu conexión',
                  ),
                  const SizedBox(height: 10),
                  _Panel(
                    child: Row(
                      children: [
                        const Icon(Icons.wifi_rounded, color: _accent),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Text(
                            'Activa tu hotspot y conecta\nla PC o TV a la red del celular.',
                            style: TextStyle(height: 1.5),
                          ),
                        ),
                        IconButton(
                          onPressed: c.openHotspotSettings,
                          icon: const Icon(Icons.open_in_new_rounded, size: 20),
                          tooltip: 'Abrir ajustes de punto de acceso',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  const _SectionLabel(
                    number: '02',
                    title: 'Prepara la transmisión',
                  ),
                  const SizedBox(height: 10),
                  _Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Resolución',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text(
                              c.quality.description,
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<CaptureQuality>(
                            showSelectedIcon: false,
                            style: SegmentedButton.styleFrom(
                              selectedBackgroundColor: _accent,
                              selectedForegroundColor: const Color(0xFF09272C),
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                            ),
                            segments: CaptureQuality.values
                                .map(
                                  (q) => ButtonSegment(
                                    value: q,
                                    label: Text(q.label),
                                  ),
                                )
                                .toList(),
                            selected: {c.quality},
                            onSelectionChanged: c.state == CastState.idle
                                ? (selection) =>
                                      c.selectQuality(selection.first)
                                : null,
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Velocidad objetivo',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 15, label: Text('15 fps')),
                              ButtonSegment(value: 30, label: Text('30 fps')),
                            ],
                            selected: {c.targetFps},
                            onSelectionChanged: c.state == CastState.idle
                                ? (values) => c.selectFrameRate(values.first)
                                : null,
                          ),
                        ),
                        Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Compartir audio interno',
                              style: TextStyle(fontSize: 14),
                            ),
                            subtitle: Text(
                              c.isStreaming
                                  ? c.audioMessage
                                  : 'Android 10+ · Apps que permiten captura',
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 11,
                              ),
                            ),
                            value: c.captureAudio,
                            onChanged: c.state == CastState.idle
                                ? c.selectAudio
                                : null,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.addresses.isEmpty
                                    ? 'No se detectó una red local'
                                    : '${c.addresses.length} ${c.addresses.length == 1 ? 'dirección local disponible' : 'direcciones locales disponibles'}',
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: c.isBusy ? null : c.refreshAddresses,
                              icon: const Icon(Icons.refresh_rounded, size: 20),
                              tooltip: 'Actualizar red',
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        if (c.addresses.isNotEmpty)
                          DropdownButtonFormField<String>(
                            key: ValueKey(c.selectedAddress),
                            initialValue: c.selectedAddress,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Dirección del celular',
                              isDense: true,
                            ),
                            items: c.addresses
                                .map(
                                  (a) => DropdownMenuItem(
                                    value: a.address,
                                    child: Text(
                                      '${a.address} · ${a.interfaceName}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: c.isBusy
                                ? null
                                : (v) {
                                    if (v != null) c.selectAddress(v);
                                  },
                          ),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: c.isBusy ? null : _manualIp,
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text(
                        'Ingresar IP manualmente',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  if (c.error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF3A2426),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.info_outline,
                              color: Color(0xFFFFB4AB),
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                c.error!,
                                style: const TextStyle(
                                  color: Color(0xFFFFCCC5),
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 56,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: active
                            ? const Color(0xFF583136)
                            : _accent,
                        foregroundColor: active
                            ? const Color(0xFFFFD9D7)
                            : const Color(0xFF09272C),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: c.isBusy
                          ? null
                          : active
                          ? c.stop
                          : c.start,
                      icon: c.isBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              active ? Icons.stop_rounded : Icons.cast_rounded,
                            ),
                      label: Text(
                        c.state == CastState.starting
                            ? 'Autoriza compartir la pantalla…'
                            : c.state == CastState.stopping
                            ? 'Deteniendo…'
                            : active
                            ? 'Detener transmisión'
                            : 'Iniciar transmisión',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionLabel(
                    number: '03',
                    title: 'Conecta tu PC o televisor',
                  ),
                  const SizedBox(height: 10),
                  _Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          active
                              ? 'Escribe esta dirección en el navegador de tu PC o TV:'
                              : 'Al iniciar, aquí aparecerán la dirección y el código para conectar tu PC o TV.',
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                        if (active && c.receiverUrl != null) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: SelectableText(
                                  c.receiverUrl!,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: _accent,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () => _copy(c.receiverUrl!),
                                icon: const Icon(Icons.copy_rounded, size: 19),
                                tooltip: 'Copiar dirección',
                              ),
                            ],
                          ),
                          const Divider(height: 28),
                          const Text(
                            'CÓDIGO DE CONEXIÓN',
                            style: TextStyle(
                              color: _muted,
                              fontSize: 10,
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SelectableText(
                            '${c.pin?.substring(0, 4)} ${c.pin?.substring(4)}',
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Compártelo solo con quien quieras conectar.',
                            style: TextStyle(color: _muted, fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _tvHelp,
                      icon: const Icon(Icons.tv_rounded, size: 20),
                      label: const Text('Conectar un televisor'),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RemoteControlScreen(controller: c),
                        ),
                      ),
                      icon: const Icon(Icons.settings_remote_rounded, size: 20),
                      label: const Text('Usar celular como control'),
                    ),
                  ),
                  if (active) ...[
                    const SizedBox(height: 16),
                    _Panel(
                      child: Row(
                        children: [
                          _Metric(value: '${c.viewers}', label: 'Receptores'),
                          _Metric(value: '${c.fps}', label: 'FPS enviados'),
                          _Metric(
                            value: c.megabitsPerSecond.toStringAsFixed(1),
                            label: 'Mbps locales',
                          ),
                          _Metric(value: duration, label: 'Tiempo'),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.hub_outlined, size: 14, color: _muted),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Red local · Audio interno · Hasta 30 fps',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _muted, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: _surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFF23343F)),
    ),
    child: child,
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.number, required this.title});
  final String number;
  final String title;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        number,
        style: const TextStyle(
          color: _accent,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

class _Device extends StatelessWidget {
  const _Device({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(icon, color: const Color(0xFFE5FAF6), size: 44),
      const SizedBox(height: 10),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12, color: Color(0xFFC1DBD9)),
      ),
    ],
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.active});
  final String label;
  final bool active;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: .18),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 6, color: active ? _accent : _muted),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(fontSize: 10, color: active ? _accent : _muted),
        ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _muted, fontSize: 9),
        ),
      ],
    ),
  );
}
