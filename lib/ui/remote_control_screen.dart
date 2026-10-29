import 'package:flutter/material.dart';

import '../cast_controller.dart';
import '../network/receiver_info.dart';

class RemoteControlScreen extends StatefulWidget {
  const RemoteControlScreen({super.key, required this.controller});
  final CastController controller;

  @override
  State<RemoteControlScreen> createState() => _RemoteControlScreenState();
}

class _RemoteControlScreenState extends State<RemoteControlScreen> {
  String? _selectedId;
  bool _sending = false;
  String _message = '';
  bool _failed = false;
  double? _draftVolume;
  CastController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    if (c.televisions.length == 1) _selectedId = c.televisions.single.id;
  }

  Future<void> _send(RemoteAction action, {Object? value}) async {
    final id = _selectedId;
    if (id == null || _sending) return;
    setState(() {
      _sending = true;
      _message = '';
    });
    final result = await c.controlTelevision(id, action, value: value);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _draftVolume = null;
      _failed = !result.ok;
      _message = result.message.isNotEmpty
          ? result.message
          : result.ok
          ? 'Cambio confirmado en la TV.'
          : 'No se confirmó el cambio.';
    });
  }

  Widget _direction(
    IconData icon,
    String label,
    RemoteAction action,
    bool enabled,
  ) => IconButton.filledTonal(
    onPressed: enabled ? () => _send(action) : null,
    icon: Icon(icon, size: 30),
    tooltip: label,
    constraints: const BoxConstraints(minWidth: 64, minHeight: 56),
  );

  Widget _card(Widget child) => Card(
    margin: const EdgeInsets.only(bottom: 18),
    child: Padding(padding: const EdgeInsets.all(18), child: child),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final televisions = c.televisions;
      ReceiverInfo? target;
      for (final television in televisions) {
        if (television.id == _selectedId) target = television;
      }
      final state = target?.state;
      final enabled =
          target?.supportsRemote == true && state != null && !_sending;
      final volume = _draftVolume ?? state?.volume ?? 1;
      return Scaffold(
        appBar: AppBar(title: const Text('Control de RapidNet')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                children: [
                  const Icon(
                    Icons.settings_remote_rounded,
                    size: 48,
                    color: Color(0xFF61E3D5),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Tu celular es el control',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Maneja la imagen y el sonido de RapidNet en la TV.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF9AAEBB), height: 1.5),
                  ),
                  const SizedBox(height: 24),
                  if (televisions.isEmpty)
                    _card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Conecta tu televisor',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            c.isStreaming
                                ? 'Abre el modo TV en el navegador del televisor e introduce el código de conexión. Después aparecerá aquí.'
                                : 'Primero inicia una transmisión y conecta el televisor al hotspot del celular. Abre Conectar un televisor para ver los pasos.',
                            style: const TextStyle(height: 1.6),
                          ),
                          if (c.receiverUrl != null) ...[
                            const SizedBox(height: 16),
                            SelectableText(
                              '${c.receiverUrl}/tv',
                              style: const TextStyle(color: Color(0xFF61E3D5)),
                            ),
                          ],
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Volver a la transmisión'),
                          ),
                        ],
                      ),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey(target?.id),
                      initialValue: target?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Televisor conectado',
                      ),
                      hint: const Text('Selecciona la TV'),
                      items: televisions
                          .map(
                            (tv) => DropdownMenuItem(
                              value: tv.id,
                              child: Text(tv.name),
                            ),
                          )
                          .toList(),
                      onChanged: _sending
                          ? null
                          : (id) => setState(() {
                              _selectedId = id;
                              _draftVolume = null;
                              _message = '';
                            }),
                    ),
                    const SizedBox(height: 14),
                    if (target == null)
                      const Text(
                        'Selecciona una TV. Si se desconectó, vuelve a conectarla antes de usar el control.',
                        style: TextStyle(height: 1.5),
                      )
                    else if (!target.supportsRemote || state == null)
                      const Text(
                        'Esperando al receptor. Si no responde, recarga la página de la TV y conecta de nuevo con el código.',
                        style: TextStyle(height: 1.5),
                      ),
                    const SizedBox(height: 12),
                    _card(
                      Column(
                        children: [
                          const Text(
                            'Navegar en RapidNet',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 18),
                          _direction(
                            Icons.keyboard_arrow_up_rounded,
                            'Arriba',
                            RemoteAction.up,
                            enabled,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _direction(
                                Icons.keyboard_arrow_left_rounded,
                                'Izquierda',
                                RemoteAction.left,
                                enabled,
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(64, 56),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed: enabled
                                    ? () => _send(RemoteAction.select)
                                    : null,
                                child: const Text('OK'),
                              ),
                              const SizedBox(width: 8),
                              _direction(
                                Icons.keyboard_arrow_right_rounded,
                                'Derecha',
                                RemoteAction.right,
                                enabled,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _direction(
                            Icons.keyboard_arrow_down_rounded,
                            'Abajo',
                            RemoteAction.down,
                            enabled,
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: enabled
                                    ? () => _send(RemoteAction.back)
                                    : null,
                                icon: const Icon(Icons.keyboard_return_rounded),
                                label: const Text('Atrás'),
                              ),
                              TextButton.icon(
                                onPressed: enabled
                                    ? () => _send(
                                        state.controlsVisible
                                            ? RemoteAction.hideControls
                                            : RemoteAction.showControls,
                                      )
                                    : null,
                                icon: const Icon(Icons.tune_rounded),
                                label: Text(
                                  state?.controlsVisible == true
                                      ? 'Ocultar botones'
                                      : 'Ver botones',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    _card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Volumen de RapidNet',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${(volume * 100).round()}%${state?.muted == true ? ' · Silenciado' : ''}',
                          ),
                          Slider(
                            value: volume,
                            divisions: 20,
                            label: '${(volume * 100).round()}%',
                            onChanged: enabled
                                ? (value) =>
                                      setState(() => _draftVolume = value)
                                : null,
                            onChangeEnd: enabled
                                ? (value) =>
                                      _send(RemoteAction.volume, value: value)
                                : null,
                          ),
                          FilledButton.tonalIcon(
                            onPressed: enabled
                                ? () => _send(
                                    RemoteAction.mute,
                                    value: !state.muted,
                                  )
                                : null,
                            icon: Icon(
                              state?.muted == true
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_off_rounded,
                            ),
                            label: Text(
                              state?.muted == true
                                  ? 'Activar sonido'
                                  : 'Silenciar',
                            ),
                          ),
                          if (state != null &&
                              (!state.audioAvailable || !state.audioReady)) ...[
                            const SizedBox(height: 12),
                            Text(
                              !state.audioAvailable
                                  ? 'El celular no está compartiendo audio.'
                                  : 'Activa el sonido una vez en la TV.',
                              style: const TextStyle(
                                color: Color(0xFF9AAEBB),
                                height: 1.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    _card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Imagen',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 14),
                          OutlinedButton.icon(
                            onPressed: enabled
                                ? () => _send(RemoteAction.rotate)
                                : null,
                            icon: const Icon(Icons.rotate_right_rounded),
                            label: const Text('Girar 90°'),
                          ),
                          const SizedBox(height: 14),
                          SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(
                                value: false,
                                label: Text('Ajustar'),
                              ),
                              ButtonSegment(value: true, label: Text('Llenar')),
                            ],
                            selected: {state?.fillScreen ?? false},
                            onSelectionChanged: enabled
                                ? (values) => _send(
                                    RemoteAction.fit,
                                    value: values.first ? 'cover' : 'contain',
                                  )
                                : null,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Llenar recorta los bordes para ocupar la pantalla.',
                            style: TextStyle(
                              color: Color(0xFF9AAEBB),
                              fontSize: 12,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: enabled
                          ? () => _send(RemoteAction.disconnect)
                          : null,
                      icon: const Icon(Icons.link_off_rounded),
                      label: const Text('Desconectar esta TV'),
                    ),
                  ],
                  if (_sending)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _message,
                          style: TextStyle(
                            color: _failed
                                ? const Color(0xFFFFB4AB)
                                : const Color(0xFF61E3D5),
                            height: 1.5,
                          ),
                        ),
                      ),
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
