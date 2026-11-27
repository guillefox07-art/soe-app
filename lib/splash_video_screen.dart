import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'app_theme.dart';

class SplashVideoScreen extends StatefulWidget {
  final Widget nextScreen;

  const SplashVideoScreen({
    super.key,
    required this.nextScreen,
  });

  @override
  State<SplashVideoScreen> createState() => _SplashVideoScreenState();
}

class _SplashVideoScreenState extends State<SplashVideoScreen> {
  static const String _prefKeySplashVisto = 'soe_splash_visto_v1';

  VideoPlayerController? _controller;
  bool _verificando = true;
  bool _videoListo = false;
  bool _navegado = false;
  Timer? _timeoutTimer;

  @override
  void initState() {
    super.initState();
    _iniciarFlujo();
  }

  Future<void> _iniciarFlujo() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final yaVisto = prefs.getBool(_prefKeySplashVisto) ?? false;

      if (yaVisto) {
        _continuar(marcarVisto: false);
        return;
      }

      if (!mounted) return;
      setState(() => _verificando = false);

      _timeoutTimer = Timer(const Duration(seconds: 6), () => _continuar());

      final controller = VideoPlayerController.asset('assets/videos/soe_splash.mp4');
      _controller = controller;
      await controller.initialize();
      await controller.setVolume(0.0);

      if (!mounted || _navegado) return;

      controller.addListener(() {
        if (!mounted || _navegado) return;
        final val = controller.value;
        if (val.isInitialized && val.duration > Duration.zero && val.position >= val.duration) {
          _continuar();
        }
      });

      setState(() => _videoListo = true);
      await controller.play();
    } catch (_) {
      _continuar();
    }
  }

  Future<void> _continuar({bool marcarVisto = true}) async {
    if (_navegado) return;
    _navegado = true;
    _timeoutTimer?.cancel();

    if (marcarVisto) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_prefKeySplashVisto, true);
      } catch (_) {}
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => widget.nextScreen),
    );
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_verificando) {
      return const Scaffold(
        backgroundColor: AppColors.surface,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _continuar(),
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: _videoListo && _controller != null
                    ? AspectRatio(
                        aspectRatio: _controller!.value.aspectRatio,
                        child: VideoPlayer(_controller!),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            'assets/images/logo_completo.jpg',
                            height: 110,
                            fit: BoxFit.contain,
                            errorBuilder: (context, error, stackTrace) => const Icon(
                              Icons.spa,
                              size: 72,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 18),
                          const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
              ),
              Positioned(
                top: 14,
                right: 16,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.surface.withValues(alpha: 0.92),
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  icon: const Icon(Icons.skip_next, size: 18, color: AppColors.primary),
                  label: const Text('Saltar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  onPressed: () => _continuar(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
