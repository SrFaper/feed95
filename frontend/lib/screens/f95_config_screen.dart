import 'package:flutter/material.dart';
import '../services/f95_service.dart';
import 'f95_login_webview_screen.dart';
import 'package:frontend/l10n/app_localizations.dart';

class F95ConfigScreen extends StatefulWidget {
  const F95ConfigScreen({super.key});

  @override
  State<F95ConfigScreen> createState() => _F95ConfigScreenState();
}

class _F95ConfigScreenState extends State<F95ConfigScreen> {
  bool tieneSesion = false;

  @override
  void initState() {
    super.initState();
    _verificar();
  }

  Future<void> _abrirLogin() async {
    final ok = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const F95LoginWebViewScreen()),
    );
    if (ok != true || !mounted) return;
    await _verificar();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.f95SesionOk)),
    );
  }

  Future<void> _verificar() async {
    final tiene = await F95Service.tieneSesion();
    setState(() => tieneSesion = tiene);
  }

  Future<void> _cerrarSesion() async {
    final l10n = AppLocalizations.of(context)!;
    await F95Service.cerrarSesion();
    if (!mounted) return;
    setState(() => tieneSesion = false);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.f95SesionCerrada)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.f95Titulo)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: tieneSesion
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.check_circle,
                    color: Color.fromARGB(255, 255, 54, 71),
                    size: 48,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.f95SesionActivaTitulo,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.f95SesionActivaDescripcion,
                    style: const TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 24),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.logout),
                    label: Text(l10n.f95CerrarSesion),
                    onPressed: _cerrarSesion,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.f95ConectarTitulo,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.f95ConectarDescripcion,
                    style: const TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.login),
                      label: Text(l10n.f95IniciarSesion),
                      onPressed: _abrirLogin,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
