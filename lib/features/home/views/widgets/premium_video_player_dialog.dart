import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class PremiumVideoPlayerDialog extends StatefulWidget {
  final String videoPath;

  const PremiumVideoPlayerDialog({
    super.key,
    this.videoPath = 'assets/videos/talentbay_premium_demo.mp4',
  });

  static Future<void> show(BuildContext context) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.85),
      builder: (context) => const PremiumVideoPlayerDialog(),
    );
  }

  @override
  State<PremiumVideoPlayerDialog> createState() =>
      _PremiumVideoPlayerDialogState();
}

class _PremiumVideoPlayerDialogState extends State<PremiumVideoPlayerDialog> {
  late VideoPlayerController _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  String _errorMessage = '';
  bool _isSeeking = false;
  double _seekPosition = 0.0;

  @override
  void initState() {
    super.initState();
    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    setState(() {
      _isInitialized = false;
      _hasError = false;
      _errorMessage = '';
    });

    try {
      _controller = VideoPlayerController.asset(widget.videoPath);
      await _controller.initialize();
      _controller.addListener(_videoListener);
      // Strictly NO autoplay - video starts paused
      await _controller.pause();

      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _errorMessage = e.toString();
        });
      }
    }
  }

  void _videoListener() {
    if (mounted && !_isSeeking) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_videoListener);
    _controller.pause();
    _controller.dispose();
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '${minutes.toString().padLeft(1, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void _togglePlayPause() {
    if (!_isInitialized) return;
    setState(() {
      if (_controller.value.isPlaying) {
        _controller.pause();
      } else {
        _controller.play();
      }
    });
  }

  void _toggleMute() {
    if (!_isInitialized) return;
    setState(() {
      if (_controller.value.volume > 0) {
        _controller.setVolume(0.0);
      } else {
        _controller.setVolume(1.0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final maxDialogWidth = screenWidth > 640 ? 600.0 : screenWidth * 0.94;

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: maxDialogWidth,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1A27),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: const Color(0xFF009CA6).withOpacity(0.35),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.6),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF0E2233),
                  border: Border(
                    bottom: BorderSide(
                      color: Color(0xFF1F2D3D),
                      width: 1,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: const Color(0xFF009CA6).withOpacity(0.20),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.auto_awesome,
                        size: 16,
                        color: Color(0xFF009CA6),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TalentBay Premium Overview',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Exclusive benefits & career advantages',
                            style: TextStyle(
                              color: Color(0xFF8CA6B7),
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Color(0xFF8CA6B7),
                        size: 20,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      splashRadius: 18,
                      tooltip: 'Close',
                    ),
                  ],
                ),
              ),

              // Player Body
              AspectRatio(
                aspectRatio: _isInitialized
                    ? (_controller.value.aspectRatio > 0
                        ? _controller.value.aspectRatio
                        : 16 / 9)
                    : 16 / 9,
                child: Container(
                  color: Colors.black,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Video Player
                      if (_isInitialized)
                        GestureDetector(
                          onTap: _togglePlayPause,
                          child: VideoPlayer(_controller),
                        ),

                      // Loading State
                      if (!_isInitialized && !_hasError)
                        const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 32,
                              height: 32,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Color(0xFF00BFA5),
                                ),
                              ),
                            ),
                            SizedBox(height: 12),
                            Text(
                              'Loading preview video...',
                              style: TextStyle(
                                color: Color(0xFF8CA6B7),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),

                      // Error State
                      if (_hasError)
                        Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: Color(0xFFF43F5E),
                                size: 36,
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Unable to play video',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _errorMessage.isNotEmpty
                                    ? _errorMessage
                                    : 'Please check your connection and retry.',
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF8CA6B7),
                                  fontSize: 10.5,
                                ),
                              ),
                              const SizedBox(height: 12),
                              ElevatedButton.icon(
                                onPressed: _initializePlayer,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF009CA6),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.refresh, size: 16),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),

                      // Big Center Play Icon when paused
                      if (_isInitialized && !_controller.value.isPlaying)
                        GestureDetector(
                          onTap: _togglePlayPause,
                          child: Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFF007A87),
                                  Color(0xFF00C2CB),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF009CA6).withOpacity(0.5),
                                  blurRadius: 14,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 38,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Bottom Control Bar
              if (_isInitialized)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  color: const Color(0xFF0E2233),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Progress Slider & Timestamps
                      Row(
                        children: [
                          Text(
                            _formatDuration(
                              _isSeeking
                                  ? Duration(seconds: _seekPosition.toInt())
                                  : _controller.value.position,
                            ),
                            style: const TextStyle(
                              color: Color(0xFF8CA6B7),
                              fontSize: 10,
                              fontFamily: 'monospace',
                            ),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 12,
                                ),
                                activeTrackColor: const Color(0xFF009CA6),
                                inactiveTrackColor: const Color(0xFF1F2D3D),
                                thumbColor: Colors.white,
                                overlayColor:
                                    const Color(0xFF009CA6).withOpacity(0.25),
                              ),
                              child: Slider(
                                min: 0.0,
                                max: _controller.value.duration.inSeconds
                                    .toDouble(),
                                value: _isSeeking
                                    ? _seekPosition
                                    : _controller.value.position.inSeconds
                                        .toDouble()
                                        .clamp(
                                          0.0,
                                          _controller.value.duration.inSeconds
                                              .toDouble(),
                                        ),
                                onChangeStart: (val) {
                                  setState(() {
                                    _isSeeking = true;
                                    _seekPosition = val;
                                  });
                                },
                                onChanged: (val) {
                                  setState(() {
                                    _seekPosition = val;
                                  });
                                },
                                onChangeEnd: (val) {
                                  _controller.seekTo(
                                    Duration(seconds: val.toInt()),
                                  );
                                  setState(() {
                                    _isSeeking = false;
                                  });
                                },
                              ),
                            ),
                          ),
                          Text(
                            _formatDuration(_controller.value.duration),
                            style: const TextStyle(
                              color: Color(0xFF8CA6B7),
                              fontSize: 10,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ],
                      ),

                      // Controls row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  _controller.value.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                                onPressed: _togglePlayPause,
                                splashRadius: 20,
                              ),
                              IconButton(
                                icon: Icon(
                                  _controller.value.volume > 0
                                      ? Icons.volume_up_rounded
                                      : Icons.volume_off_rounded,
                                  color: const Color(0xFF8CA6B7),
                                  size: 20,
                                ),
                                onPressed: _toggleMute,
                                splashRadius: 18,
                              ),
                            ],
                          ),

                          Text(
                            _controller.value.isPlaying
                                ? 'PLAYING'
                                : 'PAUSED',
                            style: const TextStyle(
                              color: Color(0xFF009CA6),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
