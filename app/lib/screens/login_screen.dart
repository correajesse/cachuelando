import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool register = false;
  String role = 'cliente';
  bool loading = false;
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final cedula = TextEditingController();
  final background = TextEditingController();

  Future<void> submit() async {
    setState(() => loading = true);
    try {
      if (register) {
        await Api.instance.register({
          'role': role,
          'name': name.text,
          'email': email.text.trim(),
          'password': password.text,
          'cedula': cedula.text.trim(),
          if (role == 'trabajador' && background.text.trim().isNotEmpty) 'background_code': background.text.trim(),
        });
      } else {
        await Api.instance.login(email.text.trim(), password.text);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  /// Cambiar la dirección del servidor (en Android; en web se usa el mismo servidor de la página).
  Future<void> editServer() async {
    final c = TextEditingController(text: Api.baseUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Servidor'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Dirección de la PC donde corre la API (mismo WiFi que este celular).'),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'http://192.168.1.10:3000'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () => Navigator.pop(context, c.text),
            child: const Text('Guardar y probar'),
          ),
        ],
      ),
    );
    if (url == null) return;
    try {
      await Api.instance.setServer(url);
      await Api.instance.trades();
      if (mounted) showOk(context, 'Conectado a ${Api.baseUrl}');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset('assets/logo/icon.png', width: 96, height: 96),
                  ),
                ),
                const SizedBox(height: 8),
                const Text('Cachuelando',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Brand.navy)),
                const Text('Tu oficio, tu cachuelo',
                    textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                const SizedBox(height: 28),
                if (register) ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'cliente', label: Text('Necesito un maestro'), icon: Icon(Icons.home)),
                      ButtonSegment(value: 'trabajador', label: Text('Soy maestro'), icon: Icon(Icons.build)),
                    ],
                    selected: {role},
                    onSelectionChanged: (s) => setState(() => role = s.first),
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Nombre')),
                  const SizedBox(height: 12),
                  TextField(
                    controller: cedula,
                    keyboardType: TextInputType.number,
                    maxLength: 10,
                    decoration: InputDecoration(
                        labelText: 'Cédula',
                        helperText: role == 'trabajador'
                            ? 'Verificamos tu cédula y antecedentes antes de activarte'
                            : 'Los maestros saben que eres un cliente verificado'),
                  ),
                  const SizedBox(height: 4),
                  if (role == 'trabajador') ...[
                    TextField(
                      controller: background,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                          labelText: 'N.º de certificado de antecedentes penales',
                          helperText: 'Gratis en la página del Ministerio del Interior (puedes enviarlo después)'),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
                TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Correo')),
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Contraseña'),
                  onSubmitted: (_) => submit(),
                ),
                if (register && role == 'trabajador')
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Comisión transparente: 10% en trabajos menores a \$100 y 5% en trabajos de \$100 o más.',
                      style: TextStyle(color: Colors.black54, fontSize: 13),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: loading ? null : submit,
                  child: loading
                      ? const SizedBox(
                          width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(register ? '¡Registrarme de una!' : 'Entrar'),
                ),
                TextButton(
                  onPressed: () => setState(() => register = !register),
                  child: Text(register ? 'Ya tengo cuenta' : '¿Nuevo? Crea tu cuenta'),
                ),
                if (!kIsWeb)
                  TextButton.icon(
                    onPressed: editServer,
                    icon: const Icon(Icons.dns_outlined, size: 18),
                    label: Text('Servidor: ${Api.baseUrl}', style: const TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(foregroundColor: Colors.black45),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
