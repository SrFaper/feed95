import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' as iaw;
import 'package:frontend/l10n/app_localizations.dart';
import '../services/f95_service.dart';

class F95LoginWebViewScreen extends StatefulWidget {
  const F95LoginWebViewScreen({super.key});

  @override
  State<F95LoginWebViewScreen> createState() => _F95LoginWebViewScreenState();
}

class _F95LoginWebViewScreenState extends State<F95LoginWebViewScreen> {
  iaw.InAppWebViewController? _controller;
  bool _cargando = true;
  bool _guardando = false;

  Future<bool> _estaLogueado() async {
    final c = _controller;
    if (c == null) return false;
    final r = await c.evaluateJavascript(
      source: "document.documentElement.getAttribute('data-logged-in')",
    );
    return r?.toString() == 'true';
  }

  Future<void> _capturar({bool manual = false}) async {
    if (_guardando || _controller == null) return;

    if (!await _estaLogueado()) {
      if (manual && mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.f95LoginNoDetectada)));
      }
      return;
    }

    setState(() => _guardando = true);

    final cookies = await iaw.CookieManager.instance().getCookies(
      url: iaw.WebUri('https://f95zone.to'),
    );
    final ua = (await _controller!.evaluateJavascript(
      source: 'navigator.userAgent',
    ))?.toString();

    final ok = await F95Service.guardarSesionDesdeWebView(
      cookies: cookies,
      userAgent: ua,
    );

    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _guardando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context)!.f95ErrorSesion)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.f95Titulo),
        actions: [
          TextButton(
            onPressed: _guardando ? null : () => _capturar(manual: true),
            child: Text(l10n.f95LoginConfirmar),
          ),
        ],
        bottom: (_cargando || _guardando)
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              l10n.f95LoginAyuda,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
          Expanded(
            child: iaw.InAppWebView(
              initialUrlRequest: iaw.URLRequest(
                url: iaw.WebUri('https://f95zone.to/login/'),
              ),
              initialSettings: iaw.InAppWebViewSettings(
                javaScriptEnabled: true,
              ),
              onWebViewCreated: (c) => _controller = c,
              onLoadStart: (_, _) {
                if (mounted) setState(() => _cargando = true);
              },
              onLoadStop: (_, _) async {
                if (mounted) setState(() => _cargando = false);
                await _capturar();
              },
            ),
          ),
        ],
      ),
    );
  }
}
