import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

List<CameraDescription> _cameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  try {
    _cameras = await availableCameras();
  } catch (e) {
    debugPrint('خطأ في تهيئة الكاميرا: $e');
  }
  runApp(const ProVideoStudioApp());
}

enum CaptureSourceMode { gallery, camera }

enum VideoOrientationMode { portrait, landscape }

class IphoneDimensionPreset {
  final String name;
  final int portraitWidth;
  final int portraitHeight;
  final bool isCustom;

  const IphoneDimensionPreset({
    required this.name,
    required this.portraitWidth,
    required this.portraitHeight,
    this.isCustom = false,
  });

  int widthFor(VideoOrientationMode mode, int customW, int customH) {
    if (isCustom) return customW;
    return mode == VideoOrientationMode.portrait ? portraitWidth : portraitHeight;
  }

  int heightFor(VideoOrientationMode mode, int customW, int customH) {
    if (isCustom) return customH;
    return mode == VideoOrientationMode.portrait ? portraitHeight : portraitWidth;
  }
}

const List<IphoneDimensionPreset> _iphonePresets = [
  IphoneDimensionPreset(
    name: 'iPhone 16',
    portraitWidth: 1179,
    portraitHeight: 2556,
  ),
  IphoneDimensionPreset(
    name: 'iPhone 17',
    portraitWidth: 1206,
    portraitHeight: 2622,
  ),
  IphoneDimensionPreset(
    name: 'iPhone 18',
    portraitWidth: 1260,
    portraitHeight: 2736,
  ),
  IphoneDimensionPreset(
    name: 'iPhone 19',
    portraitWidth: 1320,
    portraitHeight: 2868,
  ),
  IphoneDimensionPreset(
    name: 'ملء يدوي',
    portraitWidth: 1080,
    portraitHeight: 1920,
    isCustom: true,
  ),
];

class ProVideoStudioApp extends StatelessWidget {
  const ProVideoStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ProCam Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF07080B),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF2997FF),
          secondary: Color(0xFF32D74B),
          surface: Color(0xFF12141A),
        ),
        useMaterial3: true,
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: ProVideoStudioScreen(),
      ),
    );
  }
}

class ProVideoStudioScreen extends StatefulWidget {
  const ProVideoStudioScreen({super.key});

  @override
  State<ProVideoStudioScreen> createState() => _ProVideoStudioScreenState();
}

class _ProVideoStudioScreenState extends State<ProVideoStudioScreen> {
  final ImagePicker _picker = ImagePicker();

  CaptureSourceMode _sourceMode = CaptureSourceMode.gallery;
  VideoOrientationMode _orientationMode = VideoOrientationMode.portrait;
  int _selectedPresetIndex = 0;

  final TextEditingController _customWidthController =
      TextEditingController(text: '1080');
  final TextEditingController _customHeightController =
      TextEditingController(text: '1920');
  int _customWidth = 1080;
  int _customHeight = 1920;

  CameraController? _cameraController;
  int _selectedCameraIndex = 0;
  bool _isCameraInitializing = false;
  bool _isRecordingVideo = false;

  File? _selectedVideoFile;
  bool _isProcessing = false;
  double? _progressValue;
  int _progressPercent = 0;
  String _statusText = 'اختر مقطعاً من الاستوديو أو فعّل التصوير المباشر للبدء';

  bool _enableIphoneLook = true;
  bool _stretchToExactDimensions = true;

  IphoneDimensionPreset get _currentPreset => _iphonePresets[_selectedPresetIndex];

  int get _targetWidth =>
      _currentPreset.widthFor(_orientationMode, _customWidth, _customHeight);

  int get _targetHeight =>
      _currentPreset.heightFor(_orientationMode, _customWidth, _customHeight);

  double get _targetAspectRatio =>
      _targetHeight > 0 ? (_targetWidth / _targetHeight) : (9 / 16);

  @override
  void initState() {
    super.initState();
    _customWidthController.addListener(_onCustomDimensionsChanged);
    _customHeightController.addListener(_onCustomDimensionsChanged);
    if (_cameras.isNotEmpty) {
      _initCamera(_selectedCameraIndex);
    }
  }

  void _onCustomDimensionsChanged() {
    final parsedW = int.tryParse(_customWidthController.text.trim());
    final parsedH = int.tryParse(_customHeightController.text.trim());
    setState(() {
      if (parsedW != null && parsedW >= 16) _customWidth = parsedW;
      if (parsedH != null && parsedH >= 16) _customHeight = parsedH;
    });
  }

  void _swapCustomDimensions() {
    final temp = _customWidthController.text;
    _customWidthController.text = _customHeightController.text;
    _customHeightController.text = temp;
  }

  @override
  void dispose() {
    _customWidthController.dispose();
    _customHeightController.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  Future<void> _initCamera(int cameraIndex) async {
    if (_cameras.isEmpty) return;
    setState(() {
      _isCameraInitializing = true;
    });

    final previousController = _cameraController;
    _cameraController = null;
    await previousController?.dispose();

    final controller = CameraController(
      _cameras[cameraIndex],
      ResolutionPreset.high,
      enableAudio: true,
    );

    try {
      await controller.initialize();
      await controller.prepareForVideoRecording();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _cameraController = controller;
        _selectedCameraIndex = cameraIndex;
        _isCameraInitializing = false;
      });
    } catch (e) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _isCameraInitializing = false;
        _statusText = 'تعذر تشغيل الكاميرا: $e';
      });
    }
  }

  Future<void> _switchCameraLens() async {
    if (_cameras.length < 2 || _isRecordingVideo) return;
    final nextIndex = (_selectedCameraIndex + 1) % _cameras.length;
    await _initCamera(nextIndex);
  }

  Future<void> _onSourceModeChanged(CaptureSourceMode mode) async {
    if (_isProcessing || _isRecordingVideo || _sourceMode == mode) return;
    setState(() {
      _sourceMode = mode;
      _statusText = mode == CaptureSourceMode.camera
          ? 'وضع التصوير المباشر جاهز'
          : 'وضع سحب الفيديو من الاستوديو جاهز';
    });

    if (mode == CaptureSourceMode.camera && _cameraController == null) {
      await _initCamera(_selectedCameraIndex);
    }
  }

  Future<void> _pickVideoFromGallery() async {
    if (_isProcessing || _isRecordingVideo) return;
    try {
      final XFile? picked = await _picker.pickVideo(source: ImageSource.gallery);
      if (picked == null) return;
      setState(() {
        _sourceMode = CaptureSourceMode.gallery;
        _selectedVideoFile = File(picked.path);
        _progressValue = null;
        _progressPercent = 0;
        _statusText = 'تم تحديد الفيديو: ${picked.name}';
      });
    } catch (e) {
      setState(() {
        _statusText = 'خطأ أثناء فتح الاستوديو: $e';
      });
    }
  }

  Future<void> _toggleLiveVideoRecording() async {
    if (_isProcessing) return;
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      await _initCamera(_selectedCameraIndex);
      return;
    }

    try {
      if (!_isRecordingVideo) {
        await controller.startVideoRecording();
        setState(() {
          _isRecordingVideo = true;
          _progressValue = null;
          _progressPercent = 0;
          _statusText = 'جارٍ التسجيل المباشر... اضغط للإيقاف';
        });
      } else {
        final XFile recorded = await controller.stopVideoRecording();
        setState(() {
          _isRecordingVideo = false;
          _selectedVideoFile = File(recorded.path);
          _statusText = 'تم تسجيل المقطع المباشر وهو جاهز للمعالجة';
        });
      }
    } catch (e) {
      setState(() {
        _isRecordingVideo = false;
        _statusText = 'خطأ أثناء التسجيل المباشر: $e';
      });
    }
  }

  Future<double?> _probeVideoDurationMs(String path) async {
    try {
      final info = await FFprobeKit.getMediaInformation(path);
      final mediaInfo = info.getMediaInformation();
      final durationStr = mediaInfo?.getDuration();
      if (durationStr == null) return null;
      final seconds = double.tryParse(durationStr);
      if (seconds == null || seconds <= 0) return null;
      return seconds * 1000.0;
    } catch (_) {
      return null;
    }
  }

  Future<void> _processAndSaveVideo() async {
    final inputFile = _selectedVideoFile;
    if (inputFile == null) {
      setState(() {
        _statusText = 'اختر فيديو من الاستوديو أو صوّر مقطعاً مباشراً أولاً';
      });
      return;
    }
    if (_isProcessing || _isRecordingVideo) return;

    // يضمن FFmpeg أن العرض والارتفاع زوجيان لتوافق ترميز H.264
    int w = _targetWidth;
    int h = _targetHeight;
    if (w.isOdd) w += 1;
    if (h.isOdd) h += 1;

    final totalDurationMs = await _probeVideoDurationMs(inputFile.path);
    final tempDir = await getTemporaryDirectory();
    final orientationTag = _currentPreset.isCustom
        ? 'custom'
        : (_orientationMode == VideoOrientationMode.portrait ? 'portrait' : 'landscape');
    final modelSlug = _currentPreset.isCustom
        ? 'manual'
        : _currentPreset.name.toLowerCase().replaceAll(' ', '_');
    final outputPath =
        '${tempDir.path}/procam_${modelSlug}_${orientationTag}_${DateTime.now().millisecondsSinceEpoch}.mp4';

    final String scaleFilter = _stretchToExactDimensions
        ? 'scale=$w:$h,setsar=1'
        : 'scale=$w:$h:force_original_aspect_ratio=decrease,pad=$w:$h:(ow-iw)/2:(oh-ih)/2:black,setsar=1';

    final String colorFilter = _enableIphoneLook
        ? ',eq=contrast=1.08:brightness=0.02:saturation=1.12'
        : '';

    final String vfChain = '$scaleFilter$colorFilter';

    setState(() {
      _isProcessing = true;
      _progressValue = totalDurationMs != null ? 0.0 : null;
      _progressPercent = 0;
      _statusText = 'جارٍ معالجة ${_currentPreset.name} ($w × $h)...';
    });

    FFmpegKitConfig.enableStatisticsCallback((statistics) {
      final num currentTimeMs = statistics.getTime();
      if (!mounted || !_isProcessing || currentTimeMs < 0) return;

      setState(() {
        if (totalDurationMs != null && totalDurationMs > 0) {
          final double ratio = (currentTimeMs / totalDurationMs).clamp(0.0, 1.0);
          _progressValue = ratio;
          _progressPercent = (ratio * 100).round();
        } else {
          _progressValue = null;
        }
      });
    });

    final String command =
        '-y -i "${inputFile.path}" -vf "$vfChain" -c:v libx264 -preset fast -crf 20 -c:a aac -b:a 192k "$outputPath"';

    await FFmpegKit.executeAsync(command, (session) async {
      final returnCode = await session.getReturnCode();
      if (!mounted) return;

      if (ReturnCode.isSuccess(returnCode)) {
        try {
          await Gal.putVideo(outputPath, album: 'ProCam Studio');
          setState(() {
            _isProcessing = false;
            _progressValue = 1.0;
            _progressPercent = 100;
            _statusText = 'تم حفظ الفيديو (${_currentPreset.name} • $w × $h) في الاستوديو';
          });
        } catch (e) {
          setState(() {
            _isProcessing = false;
            _statusText = 'تمت المعالجة ولكن تعذر الحفظ في الاستوديو: $e';
          });
        }
      } else {
        setState(() {
          _isProcessing = false;
          _progressValue = null;
          _statusText = 'فشلت معالجة الفيديو عبر FFmpeg';
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final orientationLabel = _currentPreset.isCustom
        ? 'يدوي'
        : (_orientationMode == VideoOrientationMode.portrait ? 'عمودي' : 'بالعرض');

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: const Color(0xFF0B0D12),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF2997FF), Color(0xFF0066CC)],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.movie_filter_rounded, size: 18, color: Colors.white),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ProCam Studio',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                ),
                Text(
                  'iPhone 16–19 • Portrait/Landscape & Custom',
                  style: TextStyle(fontSize: 11, color: Colors.white54),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (_sourceMode == CaptureSourceMode.camera && _cameras.length > 1)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: IconButton.filledTonal(
                onPressed: _switchCameraLens,
                icon: const Icon(Icons.cameraswitch_rounded, size: 20),
                tooltip: 'تبديل العدسة',
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSourceModeSwitcher(),
              const SizedBox(height: 12),
              _buildPreviewStage(orientationLabel),
              const SizedBox(height: 14),
              _buildIphoneDimensionsCard(orientationLabel),
              const SizedBox(height: 12),
              _buildOptionsCard(),
              const SizedBox(height: 12),
              _buildStatusAndProgressCard(),
              const SizedBox(height: 16),
              _buildPrimaryActionButton(orientationLabel),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSourceModeSwitcher() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF12141A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _ModeTabButton(
              label: 'من الاستوديو',
              icon: Icons.photo_library_rounded,
              selected: _sourceMode == CaptureSourceMode.gallery,
              onTap: () => _onSourceModeChanged(CaptureSourceMode.gallery),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _ModeTabButton(
              label: 'تصوير مباشر',
              icon: Icons.videocam_rounded,
              selected: _sourceMode == CaptureSourceMode.camera,
              onTap: () => _onSourceModeChanged(CaptureSourceMode.camera),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewStage(String orientationLabel) {
    final clampedRatio = _targetAspectRatio.clamp(0.48, 1.85);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF151821), Color(0xFF0E1016)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _InfoPill(
                icon: _sourceMode == CaptureSourceMode.camera
                    ? Icons.sensors_rounded
                    : Icons.video_file_rounded,
                text: _sourceMode == CaptureSourceMode.camera ? 'مباشر' : 'الاستوديو',
                accent: _isRecordingVideo
                    ? const Color(0xFFFF453A)
                    : const Color(0xFF2997FF),
              ),
              const Spacer(),
              _InfoPill(
                icon: Icons.aspect_ratio_rounded,
                text: '$orientationLabel • $_targetWidth×$_targetHeight',
                accent: const Color(0xFF32D74B),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 340),
              child: AspectRatio(
                aspectRatio: clampedRatio,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF08090C),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _isRecordingVideo
                          ? const Color(0xFFFF453A)
                          : Colors.white.withOpacity(0.14),
                      width: _isRecordingVideo ? 1.8 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _sourceMode == CaptureSourceMode.camera
                      ? _buildLiveCameraBox()
                      : _buildGalleryPickerBox(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveCameraBox() {
    if (_cameras.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'لا توجد كاميرا متاحة على هذا الجهاز',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    if (_isCameraInitializing ||
        _cameraController == null ||
        !_cameraController!.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: _cameraController!.value.previewSize?.height ?? 1080,
            height: _cameraController!.value.previewSize?.width ?? 1920,
            child: CameraPreview(_cameraController!),
          ),
        ),
        if (_isRecordingVideo)
          Positioned(
            top: 10,
            right: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFF453A),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: Colors.white),
                  SizedBox(width: 5),
                  Text(
                    'REC',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Positioned(
          bottom: 10,
          left: 10,
          right: 10,
          child: Center(
            child: FilledButton.icon(
              onPressed: _toggleLiveVideoRecording,
              style: FilledButton.styleFrom(
                backgroundColor: _isRecordingVideo
                    ? const Color(0xFFFF453A)
                    : const Color(0xFF32D74B),
                foregroundColor: _isRecordingVideo ? Colors.white : Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              icon: Icon(
                _isRecordingVideo ? Icons.stop_rounded : Icons.fiber_manual_record,
                size: 18,
              ),
              label: Text(
                _isRecordingVideo ? 'إيقاف' : 'تصوير',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGalleryPickerBox() {
    final hasFile = _selectedVideoFile != null;
    final fileName =
        hasFile ? _selectedVideoFile!.path.split(Platform.pathSeparator).last : '';

    return Container(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (hasFile ? const Color(0xFF32D74B) : const Color(0xFF2997FF))
                  .withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasFile ? Icons.check_circle_rounded : Icons.video_call_rounded,
              size: 28,
              color: hasFile ? const Color(0xFF32D74B) : const Color(0xFF2997FF),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            hasFile ? fileName : 'اسحب فيديو من الاستوديو',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: _pickVideoFromGallery,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.folder_open_rounded, size: 17),
            label: Text(
              hasFile ? 'تغيير الفيديو' : 'اختيار من الاستوديو',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIphoneDimensionsCard(String orientationLabel) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF12141A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'أبعاد iPhone (16–19) والملء اليدوي',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF2997FF).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$orientationLabel • $_targetWidth×$_targetHeight',
                  style: const TextStyle(
                    color: Color(0xFF5AC8FA),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (!_currentPreset.isCustom) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _OrientationChip(
                    label: 'عمودي',
                    subtitle: 'Portrait',
                    icon: Icons.stay_current_portrait_rounded,
                    selected: _orientationMode == VideoOrientationMode.portrait,
                    onTap: () => setState(() {
                      _orientationMode = VideoOrientationMode.portrait;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _OrientationChip(
                    label: 'بالعرض',
                    subtitle: 'Landscape',
                    icon: Icons.stay_current_landscape_rounded,
                    selected: _orientationMode == VideoOrientationMode.landscape,
                    onTap: () => setState(() {
                      _orientationMode = VideoOrientationMode.landscape;
                    }),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _iphonePresets.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 2.35,
            ),
            itemBuilder: (context, index) {
              final preset = _iphonePresets[index];
              final isSelected = index == _selectedPresetIndex;
              final w = preset.widthFor(_orientationMode, _customWidth, _customHeight);
              final h = preset.heightFor(_orientationMode, _customWidth, _customHeight);

              return InkWell(
                onTap: () => setState(() => _selectedPresetIndex = index),
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF2997FF).withOpacity(0.18)
                        : const Color(0xFF181B23),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF2997FF)
                          : Colors.white.withOpacity(0.07),
                      width: isSelected ? 1.4 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              preset.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: isSelected
                                    ? Colors.white
                                    : Colors.white.withOpacity(0.88),
                              ),
                            ),
                          ),
                          if (isSelected)
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 16,
                              color: Color(0xFF2997FF),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$w × $h',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isSelected ? const Color(0xFF64D2FF) : Colors.white54,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (_currentPreset.isCustom) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF181B23),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF2997FF).withOpacity(0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'إدخال الأبعاد يدوياً (بالبكسل)',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _isProcessing ? null : _swapCustomDimensions,
                        icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                        label: const Text('عكس', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _customWidthController,
                          enabled: !_isProcessing,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: InputDecoration(
                            labelText: 'العرض (Width)',
                            filled: true,
                            fillColor: const Color(0xFF101217),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _customHeightController,
                          enabled: !_isProcessing,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: InputDecoration(
                            labelText: 'الارتفاع (Height)',
                            filled: true,
                            fillColor: const Color(0xFF101217),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionsCard() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF12141A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            title: const Text(
              'تمديد حر للأبعاد المحددة مباشرة',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'إيقافه يضيف حواف سوداء للحفاظ على نسبة الأبعاد الأصلية',
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
            value: _stretchToExactDimensions,
            onChanged: _isProcessing
                ? null
                : (v) => setState(() => _stretchToExactDimensions = v),
          ),
          Divider(
            height: 1,
            indent: 14,
            endIndent: 14,
            color: Colors.white.withOpacity(0.07),
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            title: const Text(
              'تلوين iPhone Studio',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'تحسين التباين والإشباع اللوني للمقطع',
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
            value: _enableIphoneLook,
            onChanged: _isProcessing
                ? null
                : (v) => setState(() => _enableIphoneLook = v),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusAndProgressCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF12141A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isProcessing
                    ? Icons.sync_rounded
                    : (_progressPercent == 100
                        ? Icons.verified_rounded
                        : Icons.info_outline_rounded),
                size: 18,
                color: _progressPercent == 100
                    ? const Color(0xFF32D74B)
                    : const Color(0xFF2997FF),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _statusText,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          if (_isProcessing || _progressValue != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: _progressValue,
                minHeight: 8,
                backgroundColor: Colors.white10,
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF32D74B)),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'تقدم المعالجة',
                  style: TextStyle(fontSize: 11.5, color: Colors.white54),
                ),
                Text(
                  '$_progressPercent%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF32D74B),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPrimaryActionButton(String orientationLabel) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: _isProcessing
            ? null
            : const LinearGradient(
                colors: [Color(0xFF2997FF), Color(0xFF0A66C2)],
              ),
        boxShadow: _isProcessing
            ? []
            : [
                BoxShadow(
                  color: const Color(0xFF2997FF).withOpacity(0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: FilledButton.icon(
        onPressed: _isProcessing ? null : _processAndSaveVideo,
        style: FilledButton.styleFrom(
          backgroundColor: _isProcessing ? Colors.white12 : Colors.transparent,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        icon: _isProcessing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : const Icon(Icons.auto_fix_high_rounded, size: 20),
        label: Text(
          _isProcessing
              ? 'جارٍ المعالجة والحفظ...'
              : 'معالجة وحفظ • ${_currentPreset.name} ($orientationLabel)',
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF2997FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: selected ? Colors.white : Colors.white60),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                color: selected ? Colors.white : Colors.white70,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrientationChip extends StatelessWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _OrientationChip({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF2997FF).withOpacity(0.18)
              : const Color(0xFF181B23),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xFF2997FF)
                : Colors.white.withOpacity(0.07),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: selected ? const Color(0xFF5AC8FA) : Colors.white60,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : Colors.white.withOpacity(0.85),
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color accent;

  const _InfoPill({
    required this.icon,
    required this.text,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withOpacity(0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}