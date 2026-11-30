import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';

List<CameraDescription> _cameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));
  try {
    _cameras = await availableCameras();
  } catch (e) {
    debugPrint("خطأ في تهيئة الكاميرا: $e");
  }
  runApp(const ProVideoStudioApp());
}

class ProVideoStudioApp extends StatelessWidget {
  const ProVideoStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ProCam Resizer Studio',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF09090B),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF3B82F6),
          secondary: Color(0xFF10B981),
          surface: Color(0xFF141418),
        ),
      ),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: ProVideoStudioScreen(),
      ),
    );
  }
}

class DeviceDimension {
  final String name;
  final String tag;
  final int width;
  final int height;

  DeviceDimension({
    required this.name,
    required this.tag,
    required this.width,
    required this.height,
  });
}

class ProVideoStudioScreen extends StatefulWidget {
  const ProVideoStudioScreen({super.key});

  @override
  State<ProVideoStudioScreen> createState() => _ProVideoStudioScreenState();
}

class _ProVideoStudioScreenState extends State<ProVideoStudioScreen> {
  CameraController? _cameraController;
  int _selectedCameraIndex = 0;
  bool _isRecording = false;
  bool _showGrid = true;
  bool _flashOn = false;

  Timer? _recordTimer;
  int _recordSeconds = 0;

  File? _selectedVideo;
  String _videoSourceLabel = "لم يتم تحديد فيديو بعد";
  bool _isProcessing = false;
  bool _enableIphoneLook = true;

  double? _progressValue;
  int _progressPercent = 0;

  String? _statusBannerText;
  bool _isSuccessStatus = true;

  final List<DeviceDimension> _presets = [
    DeviceDimension(name: "iPhone 17 Pro Max", tag: "ProMotion", width: 1320, height: 2868),
    DeviceDimension(name: "iPhone 18 Pro Max", tag: "مقترح", width: 1340, height: 2900),
    DeviceDimension(name: "iPhone 19 Ultra", tag: "مقترح", width: 1400, height: 3040),
    DeviceDimension(name: "iPhone 17 / 18", tag: "قياسي", width: 1206, height: 2622),
    DeviceDimension(name: "Reels / TikTok", tag: "9:16", width: 1080, height: 1920),
    DeviceDimension(name: "YouTube 4K", tag: "16:9", width: 3840, height: 2160),
  ];

  int _selectedPresetIndex = 0;
  final TextEditingController _widthController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _applyPreset(0);
    if (_cameras.isNotEmpty) {
      _initCamera(_selectedCameraIndex);
    }
  }

  Future<void> _initCamera(int index) async {
    if (_cameras.isEmpty) return;
    await _cameraController?.dispose();

    final controller = CameraController(
      _cameras[index],
      ResolutionPreset.high,
      enableAudio: true,
    );

    try {
      await controller.initialize();
      if (mounted) {
        setState(() {
          _cameraController = controller;
          _selectedCameraIndex = index;
          _flashOn = false;
        });
      }
    } catch (e) {
      debugPrint("تعذر تشغيل الكاميرا: $e");
    }
  }

  void _switchCamera() {
    if (_cameras.length < 2 || _isRecording) return;
    HapticFeedback.lightImpact();
    final nextIndex = (_selectedCameraIndex + 1) % _cameras.length;
    _initCamera(nextIndex);
  }

  Future<void> _toggleFlash() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) return;
    try {
      final newMode = _flashOn ? FlashMode.off : FlashMode.torch;
      await _cameraController!.setFlashMode(newMode);
      setState(() => _flashOn = !_flashOn);
    } catch (_) {}
  }

  void _startTimer() {
    _recordSeconds = 0;
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _recordSeconds++);
    });
  }

  String _formatDuration(int totalSeconds) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return "$mins:$secs";
  }

  Future<void> _toggleRecordVideo() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      _showStatus("الكاميرا غير متاحة على هذا الجهاز", isSuccess: false);
      return;
    }

    HapticFeedback.mediumImpact();

    if (_isRecording) {
      _recordTimer?.cancel();
      final XFile file = await _cameraController!.stopVideoRecording();
      setState(() {
        _isRecording = false;
        _selectedVideo = File(file.path);
        _videoSourceLabel = "مقطع مصوّر بالكاميرا (${_formatDuration(_recordSeconds)})";
      });
      _showStatus("تم التقاط الفيديو بنجاح وجاهز للمعالجة", isSuccess: true);
    } else {
      await _cameraController!.startVideoRecording();
      _startTimer();
      setState(() {
        _isRecording = true;
        _statusBannerText = null;
      });
    }
  }

  Future<void> _pickVideo() async {
    final picker = ImagePicker();
    final XFile? video = await picker.pickVideo(source: ImageSource.gallery);
    if (video != null) {
      setState(() {
        _selectedVideo = File(video.path);
        _videoSourceLabel = "فيديو من الاستوديو: ${video.name}";
      });
      _showStatus("تم استيراد الفيديو من الاستوديو", isSuccess: true);
    }
  }

  void _applyPreset(int index) {
    setState(() {
      _selectedPresetIndex = index;
      _widthController.text = _presets[index].width.toString();
      _heightController.text = _presets[index].height.toString();
    });
  }

  void _swapDimensions() {
    HapticFeedback.selectionClick();
    final temp = _widthController.text;
    setState(() {
      _widthController.text = _heightController.text;
      _heightController.text = temp;
      _selectedPresetIndex = -1;
    });
  }

  void _showStatus(String msg, {required bool isSuccess}) {
    setState(() {
      _statusBannerText = msg;
      _isSuccessStatus = isSuccess;
    });
  }

  void _showAddPresetDialog() {
    final nameCtrl = TextEditingController();
    final wCtrl = TextEditingController();
    final hCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141418),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          left: 20,
          right: 20,
          top: 20,
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                "إضافة أبعاد جهاز مخصصة",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              _buildProTextField(
                controller: nameCtrl,
                label: "اسم الجهاز (مثلاً: iPhone 19 Pro)",
                icon: Icons.phone_iphone,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildProTextField(
                      controller: wCtrl,
                      label: "العرض (Width)",
                      icon: Icons.swap_horiz,
                      isNumber: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildProTextField(
                      controller: hCtrl,
                      label: "الارتفاع (Height)",
                      icon: Icons.swap_vert,
                      isNumber: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () {
                  final w = int.tryParse(wCtrl.text);
                  final h = int.tryParse(hCtrl.text);
                  if (nameCtrl.text.isNotEmpty && w != null && h != null && w > 0 && h > 0) {
                    setState(() {
                      _presets.insert(
                        0,
                        DeviceDimension(name: nameCtrl.text, tag: "مخصص", width: w, height: h),
                      );
                      _applyPreset(0);
                    });
                    Navigator.pop(ctx);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3B82F6),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text("حفظ وإضافة للقائمة", style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _processVideo() async {
    if (_isRecording) {
      _showStatus("يرجى إيقاف التصوير أولاً", isSuccess: false);
      return;
    }
    if (_selectedVideo == null) {
      _showStatus("يرجى تصوير فيديو أو اختياره من الاستوديو أولاً", isSuccess: false);
      return;
    }

    int? targetWidth = int.tryParse(_widthController.text);
    int? targetHeight = int.tryParse(_heightController.text);

    if (targetWidth == null || targetHeight == null || targetWidth <= 0 || targetHeight <= 0) {
      _showStatus("يرجى إدخال قيم صحيحة للعرض والارتفاع", isSuccess: false);
      return;
    }

    if (targetWidth % 2 != 0) targetWidth += 1;
    if (targetHeight % 2 != 0) targetHeight += 1;

    setState(() {
      _isProcessing = true;
      _progressValue = 0.0;
      _progressPercent = 0;
      _statusBannerText = null;
    });

    try {
      double? totalDurationMs;
      final mediaInfoSession = await FFprobeKit.getMediaInformation(_selectedVideo!.path);
      final durationStr = mediaInfoSession.getMediaInformation()?.getDuration();
      if (durationStr != null) {
        final durationSec = double.tryParse(durationStr);
        if (durationSec != null && durationSec > 0) {
          totalDurationMs = durationSec * 1000.0;
        }
      }

      FFmpegKitConfig.enableStatisticsCallback((statistics) {
        final double currentTimeMs = statistics.getTime();
        if (!mounted || !_isProcessing || currentTimeMs <= 0) return;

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

      final dir = await getTemporaryDirectory();
      final outputPath = "${dir.path}/pro_studio_${DateTime.now().millisecondsSinceEpoch}.mp4";

      final String iphoneFilter = _enableIphoneLook
          ? ",eq=contrast=1.08:brightness=0.02:saturation=1.18:gamma=1.02,unsharp=5:5:0.4:5:5:0.0"
          : "";

      final String command =
          '-y -i "${_selectedVideo!.path}" -vf "scale=$targetWidth:$targetHeight,setsar=1:1$iphoneFilter" -c:v libx264 -preset fast -crf 20 -c:a copy "$outputPath"';

      await FFmpegKit.execute(command).then((session) async {
        final returnCode = await session.getReturnCode();
        if (ReturnCode.isSuccess(returnCode)) {
          if (mounted) {
            setState(() {
              _progressValue = 1.0;
              _progressPercent = 100;
            });
          }
          await Gal.putVideo(outputPath);
          _showStatus("تم التصدير والحفظ في الاستوديو (${targetWidth}×$targetHeight)", isSuccess: true);
        } else if (ReturnCode.isCancel(returnCode)) {
          _showStatus("تم إلغاء عملية المعالجة", isSuccess: false);
        } else {
          _showStatus("فشلت عملية المعالجة، تأكد من صيغة الفيديو", isSuccess: false);
        }
      });
    } catch (e) {
      _showStatus("حدث خطأ غير متوقع: $e", isSuccess: false);
    } finally {
      FFmpegKitConfig.enableStatisticsCallback(null);
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _cameraController?.dispose();
    _widthController.dispose();
    _heightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool cameraReady = _cameraController != null && _cameraController!.value.isInitialized;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF3B82F6), Color(0xFF8B5CF6)],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.movie_filter_rounded, size: 20, color: Colors.white),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("ProCam Studio", style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                Text("تحكم حر بالأبعاد وطابع iPhone", style: TextStyle(fontSize: 11, color: Colors.white54)),
              ],
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: _isProcessing || _isRecording ? null : _pickVideo,
            icon: const Icon(Icons.photo_library_outlined, size: 18, color: Color(0xFF60A5FA)),
            label: const Text("الاستوديو", style: TextStyle(color: Color(0xFF60A5FA))),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildCameraViewfinder(cameraReady),
            const SizedBox(height: 14),
            _buildSelectedVideoCard(),
            const SizedBox(height: 16),
            _buildIphoneStyleCard(),
            const SizedBox(height: 16),
            _buildDimensionsSection(),
            const SizedBox(height: 22),
            if (_isProcessing) ...[
              _buildProgressCard(),
              const SizedBox(height: 16),
            ],
            if (_statusBannerText != null) ...[
              _buildStatusBanner(),
              const SizedBox(height: 14),
            ],
            _buildExportButton(),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraViewfinder(bool cameraReady) {
    return Container(
      height: 290,
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: _isRecording ? Colors.redAccent : Colors.white12,
          width: _isRecording ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.5),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cameraReady)
            CameraPreview(_cameraController!)
          else
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.videocam_off_outlined, size: 42, color: Colors.white24),
                  SizedBox(height: 8),
                  Text("الكاميرا غير مفعلة (يمكنك الاستيراد من الاستوديو)",
                      style: TextStyle(color: Colors.white38, fontSize: 12)),
                ],
              ),
            ),
          if (_showGrid && cameraReady)
            IgnorePointer(
              child: CustomPaint(painter: _GridPainter()),
            ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _isRecording ? Colors.redAccent : Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isRecording ? Icons.fiber_manual_record : Icons.hd_outlined,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _isRecording ? "REC ${_formatDuration(_recordSeconds)}" : "PRO CAM",
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    _buildGlassCircleBtn(
                      icon: _showGrid ? Icons.grid_on : Icons.grid_off,
                      onTap: () => setState(() => _showGrid = !_showGrid),
                    ),
                    const SizedBox(width: 8),
                    _buildGlassCircleBtn(
                      icon: _flashOn ? Icons.flash_on : Icons.flash_off,
                      onTap: _toggleFlash,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            bottom: 14,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(width: 44),
                GestureDetector(
                  onTap: _isProcessing ? null : _toggleRecordVideo,
                  child: Container(
                    width: 68,
                    height: 68,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        borderRadius: BorderRadius.circular(_isRecording ? 8 : 34),
                      ),
                      margin: EdgeInsets.all(_isRecording ? 12 : 0),
                    ),
                  ),
                ),
                _buildGlassCircleBtn(
                  icon: Icons.cameraswitch_rounded,
                  size: 44,
                  onTap: _switchCamera,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlassCircleBtn({required IconData icon, required VoidCallback onTap, double size = 36}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(size),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.black54,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white12),
        ),
        child: Icon(icon, size: size * 0.5, color: Colors.white),
      ),
    );
  }

  Widget _buildSelectedVideoCard() {
    final bool hasVideo = _selectedVideo != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hasVideo ? const Color(0xFF10B981).withOpacity(0.4) : Colors.white10),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: hasVideo ? const Color(0xFF10B981).withOpacity(0.15) : Colors.white10,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              hasVideo ? Icons.check_circle_rounded : Icons.video_file_outlined,
              color: hasVideo ? const Color(0xFF10B981) : Colors.white54,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("المصدر المحدد", style: TextStyle(fontSize: 11, color: Colors.white54)),
                Text(
                  _videoSourceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIphoneStyleCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF1E1B4B).withOpacity(0.65),
            const Color(0xFF141418),
          ],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF6366F1).withOpacity(0.35)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF6366F1).withOpacity(0.2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.auto_awesome, color: Color(0xFFA5B4FC), size: 22),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "معالجة ألوان iPhone Pro",
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 2),
                Text(
                  "تباين HDR، تشبع طبيعي، وحدة تفاصيل (CRF 20)",
                  style: TextStyle(fontSize: 11, color: Colors.white60),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: _enableIphoneLook,
            activeColor: const Color(0xFF6366F1),
            onChanged: _isProcessing ? null : (val) => setState(() => _enableIphoneLook = val),
          ),
        ],
      ),
    );
  }

  Widget _buildDimensionsSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "أبعاد الأجهزة الجاهزة",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              TextButton.icon(
                onPressed: _showAddPresetDialog,
                icon: const Icon(Icons.add_circle_outline, size: 17),
                label: const Text("إضافة جهاز", style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF60A5FA),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 66,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _presets.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (ctx, index) {
                final item = _presets[index];
                final isSelected = _selectedPresetIndex == index;
                return GestureDetector(
                  onTap: () => _applyPreset(index),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected ? const Color(0xFF3B82F6).withOpacity(0.18) : const Color(0xFF1C1C22),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected ? const Color(0xFF3B82F6) : Colors.white10,
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isSelected ? Colors.white : Colors.white70,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white10,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(item.tag, style: const TextStyle(fontSize: 9, color: Colors.white60)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "${item.width} × ${item.height} px",
                          style: TextStyle(
                            fontSize: 11,
                            color: isSelected ? const Color(0xFF93C5FD) : Colors.white38,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(color: Colors.white10, height: 1),
          ),
          const Text(
            "تخصيص حر للأبعاد (تمدد غير مقيد)",
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white70),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildProTextField(
                  controller: _widthController,
                  label: "العرض (W)",
                  isNumber: true,
                  onChanged: (_) => setState(() => _selectedPresetIndex = -1),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: IconButton(
                  onPressed: _swapDimensions,
                  icon: const Icon(Icons.swap_horiz_rounded, color: Color(0xFF60A5FA)),
                  tooltip: "عكس الطول والعرض",
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF1C1C22),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              Expanded(
                child: _buildProTextField(
                  controller: _heightController,
                  label: "الارتفاع (H)",
                  isNumber: true,
                  onChanged: (_) => setState(() => _selectedPresetIndex = -1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProTextField({
    required TextEditingController controller,
    required String label,
    IconData? icon,
    bool isNumber = false,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 12, color: Colors.white54),
        prefixIcon: icon != null ? Icon(icon, size: 18, color: Colors.white38) : null,
        filled: true,
        fillColor: const Color(0xFF1C1C22),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF3B82F6), width: 1.5),
        ),
      ),
    );
  }

  Widget _buildProgressCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF141418),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF3B82F6).withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "جاري معالجة وتصدير الفيديو...",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
              Row(
                children: [
                  Text(
                    _progressValue != null ? "$_progressPercent%" : "جاري الحساب...",
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF60A5FA),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton.icon(
                    onPressed: () async {
                      await FFmpegKit.cancel();
                    },
                    icon: const Icon(Icons.close_rounded, size: 16, color: Color(0xFFEF4444)),
                    label: const Text(
                      "إلغاء",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFEF4444),
                      ),
                    ),
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444).withOpacity(0.12),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: _progressValue,
              minHeight: 10,
              backgroundColor: const Color(0xFF1C1C22),
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF3B82F6)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBanner() {
    final color = _isSuccessStatus ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Icon(_isSuccessStatus ? Icons.check_circle : Icons.error_outline, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _statusBannerText!,
              style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExportButton() {
    return Container(
      height: 56,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2563EB), Color(0xFF7C3AED)],
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3B82F6).withOpacity(0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ElevatedButton(
        onPressed: _isProcessing ? null : _processVideo,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: _isProcessing
            ? const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  ),
                  SizedBox(width: 12),
                  Text("جاري معالجة وتصدير الفيديو...", style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ],
              )
            : const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.ios_share_rounded, color: Colors.white),
                  SizedBox(width: 10),
                  Text(
                    "تصدير وحفظ في الاستوديو",
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ],
              ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.22)
      ..strokeWidth = 0.8;

    final thirdW = size.width / 3;
    final thirdH = size.height / 3;

    canvas.drawLine(Offset(thirdW, 0), Offset(thirdW, size.height), paint);
    canvas.drawLine(Offset(thirdW * 2, 0), Offset(thirdW * 2, size.height), paint);
    canvas.drawLine(Offset(0, thirdH), Offset(size.width, thirdH), paint);
    canvas.drawLine(Offset(0, thirdH * 2), Offset(size.width, thirdH * 2), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}