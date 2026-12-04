import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

void main() {
  runApp(const KurirProApp());
}

class KurirProApp extends StatelessWidget {
  const KurirProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kurir Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFEE4D2D)),
        useMaterial3: true,
      ),
      home: const HomeDashboard(),
    );
  }
}

class PaketModel {
  String resi;
  String nama;
  String wa;
  String alamat;
  double? lat;
  double? lng;
  bool isCod;
  int nominalCod;
  bool terkirim;
  String waktuSelesai;

  PaketModel({
    required this.resi,
    required this.nama,
    required this.wa,
    required this.alamat,
    this.lat,
    this.lng,
    this.isCod = false,
    this.nominalCod = 0,
    this.terkirim = false,
    this.waktuSelesai = '',
  });

  Map<String, dynamic> toJson() => {
        'resi': resi,
        'nama': nama,
        'wa': wa,
        'alamat': alamat,
        'lat': lat,
        'lng': lng,
        'isCod': isCod,
        'nominalCod': nominalCod,
        'terkirim': terkirim,
        'waktuSelesai': waktuSelesai,
      };

  factory PaketModel.fromJson(Map<String, dynamic> json) => PaketModel(
        resi: json['resi'] ?? '',
        nama: json['nama'] ?? 'Pelanggan',
        wa: json['wa'] ?? '',
        alamat: json['alamat'] ?? '',
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        isCod: json['isCod'] ?? false,
        nominalCod: json['nominalCod'] ?? 0,
        terkirim: json['terkirim'] ?? false,
        waktuSelesai: json['waktuSelesai'] ?? '',
      );
}

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({super.key});

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  int _selectedIndex = 0;
  List<PaketModel> daftarPaket = [];
  Map<String, Map<String, dynamic>> databasePelanggan = {};
  LatLng posisiKurir = const LatLng(3.0123, 99.6543);
  String kataKunciCari = '';
  final formatRupiah = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  @override
  void initState() {
    super.initState();
    _muatDataLokal();
    _ambilLokasiKurir();
  }

  Future<void> _muatDataLokal() async {
    final prefs = await SharedPreferences.getInstance();
    final paketJson = prefs.getString('daftar_paket');
    final dbJson = prefs.getString('db_pelanggan');

    if (dbJson != null) {
      final decoded = jsonDecode(dbJson) as Map<String, dynamic>;
      databasePelanggan = decoded.map((k, v) => MapEntry(k, Map<String, dynamic>.from(v)));
    }

    if (paketJson != null) {
      final list = jsonDecode(paketJson) as List;
      setState(() {
        daftarPaket = list.map((e) => PaketModel.fromJson(e)).toList();
      });
    }
  }

  Future<void> _simpanDataLokal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('daftar_paket', jsonEncode(daftarPaket.map((e) => e.toJson()).toList()));
    await prefs.setString('db_pelanggan', jsonEncode(databasePelanggan));
  }

  Future<void> _ambilLokasiKurir() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }

    Position pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
    setState(() {
      posisiKurir = LatLng(pos.latitude, pos.longitude);
    });
  }

  Future<void> _scanResiKamera() async {
    final picker = ImagePicker();
    final XFile? foto = await picker.pickImage(source: ImageSource.camera, imageQuality: 85);
    if (foto == null) return;

    final inputImage = InputImage.fromFilePath(foto.path);
    final barcodeScanner = BarcodeScanner();
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);

    final barcodes = await barcodeScanner.processImage(inputImage);
    final recognizedText = await textRecognizer.processImage(inputImage);

    String nomorResi = barcodes.isNotEmpty
        ? (barcodes.first.rawValue ?? 'RESI-${DateTime.now().millisecondsSinceEpoch}')
        : 'RESI-${DateTime.now().millisecondsSinceEpoch}';

    String fullText = recognizedText.text;
    String nomorWa = _ekstrakNomorWa(fullText);
    String nama = _ekstrakNama(fullText);
    String alamat = _ekstrakAlamat(fullText);
    bool isCod = fullText.toUpperCase().contains('COD');
    int nominalCod = isCod ? _ekstrakNominalCod(fullText) : 0;

    double? savedLat;
    double? savedLng;
    String kunciSync = nomorWa.isNotEmpty ? nomorWa : nama.toLowerCase().trim();

    if (databasePelanggan.containsKey(kunciSync)) {
      savedLat = (databasePelanggan[kunciSync]!['lat'] as num?)?.toDouble();
      savedLng = (databasePelanggan[kunciSync]!['lng'] as num?)?.toDouble();
      if (nomorWa.isEmpty && databasePelanggan[kunciSync]!['wa'] != null) {
        nomorWa = databasePelanggan[kunciSync]!['wa'];
      }
    }

    await barcodeScanner.close();
    await textRecognizer.close();

    if (!mounted) return;
    _tampilkanFormPaket(
      PaketModel(
        resi: nomorResi,
        nama: nama,
        wa: nomorWa,
        alamat: alamat,
        lat: savedLat,
        lng: savedLng,
        isCod: isCod,
        nominalCod: nominalCod,
      ),
      isBaru: true,
      isPelangganLama: savedLat != null,
    );
  }

  String _ekstrakNomorWa(String text) {
    final regex = RegExp(r'(?:\+62|62|0)8[1-9][0-9]{7,11}');
    final match = regex.firstMatch(text.replaceAll('-', '').replaceAll(' ', ''));
    if (match != null) {
      String raw = match.group(0)!;
      if (raw.startsWith('0')) return '62${raw.substring(1)}';
      if (raw.startsWith('+')) return raw.substring(1);
      return raw;
    }
    return '';
  }

  String _ekstrakNama(String text) {
    final lines = text.split('\n');
    for (int i = 0; i < lines.length; i++) {
      String lower = lines[i].toLowerCase();
      if (lower.contains('penerima') || lower.contains('kepada') || lower.contains('receiver')) {
        String bersih = lines[i].replaceAll(RegExp(r'(?i)(penerima|kepada|receiver)\s*:?\s*'), '').trim();
        if (bersih.length > 2) return bersih;
        if (i + 1 < lines.length) return lines[i + 1].trim();
      }
    }
    return lines.isNotEmpty ? lines.first.trim() : 'Pelanggan Baru';
  }

  String _ekstrakAlamat(String text) {
    final lines = text.split('\n');
    return lines.length > 2 ? lines.sublist(1, min(lines.length, 6)).join(', ') : text;
  }

  int _ekstrakNominalCod(String text) {
    final regex = RegExp(r'(?:Rp\.?\s*|COD\s*:?\s*)([0-9]{1,3}(?:[.,][0-9]{3})+)');
    final match = regex.firstMatch(text);
    if (match != null) {
      String angka = match.group(1)!.replaceAll('.', '').replaceAll(',', '');
      return int.tryParse(angka) ?? 0;
    }
    return 0;
  }

  Future<void> _prosesLinkShareloc(PaketModel paket, String teksPesanWa) async {
    final urlRegex = RegExp(r'(https?://[^\s]+)');
    final match = urlRegex.firstMatch(teksPesanWa);
    if (match == null) {
      _notif('Tidak ditemukan link Maps pada teks yang ditempel.');
      return;
    }

    String link = match.group(0)!;
    String finalUrl = link;

    if (link.contains('goo.gl') || link.contains('bit.ly')) {
      try {
        final client = http.Client();
        final request = http.Request('GET', Uri.parse(link))..followRedirects = true;
        final response = await client.send(request);
        finalUrl = response.request?.url.toString() ?? link;
      } catch (_) {}
    }

    final coordRegex = RegExp(r'(-?\d+\.\d+)[,\s]+(-?\d+\.\d+)');
    final coordMatch = coordRegex.firstMatch(finalUrl);

    if (coordMatch != null) {
      double lat = double.parse(coordMatch.group(1)!);
      double lng = double.parse(coordMatch.group(2)!);

      setState(() {
        paket.lat = lat;
        paket.lng = lng;
        String kunciSync = paket.wa.isNotEmpty ? paket.wa : paket.nama.toLowerCase().trim();
        databasePelanggan[kunciSync] = {
          'nama': paket.nama,
          'wa': paket.wa,
          'lat': lat,
          'lng': lng,
        };
      });
      await _simpanDataLokal();
      _notif('Titik GPS ${paket.nama} terkunci & tersimpan di database!');
    } else {
      _notif('Gagal membaca koordinat dari link tersebut.');
    }
  }

  void _urutkanRuteTerdekat() {
    List<PaketModel> denganTitik =
        daftarPaket.where((p) => p.lat != null && p.lng != null && !p.terkirim).toList();
    List<PaketModel> tanpaTitik =
        daftarPaket.where((p) => (p.lat == null || p.lng == null) && !p.terkirim).toList();
    List<PaketModel> selesai = daftarPaket.where((p) => p.terkirim).toList();

    List<PaketModel> hasilUrut = [];
    LatLng titikSaatIni = posisiKurir;

    while (denganTitik.isNotEmpty) {
      denganTitik.sort((a, b) {
        double jarakA = Geolocator.distanceBetween(
            titikSaatIni.latitude, titikSaatIni.longitude, a.lat!, a.lng!);
        double jarakB = Geolocator.distanceBetween(
            titikSaatIni.latitude, titikSaatIni.longitude, b.lat!, b.lng!);
        return jarakA.compareTo(jarakB);
      });

      PaketModel terdekat = denganTitik.removeAt(0);
      hasilUrut.add(terdekat);
      titikSaatIni = LatLng(terdekat.lat!, terdekat.lng!);
    }

    setState(() {
      daftarPaket = [...hasilUrut, ...tanpaTitik, ...selesai];
    });
    _simpanDataLokal();
    _notif('Rute diurutkan: ${hasilUrut.length} titik dari terdekat sampai akhir!');
  }

  void _notif(String pesan) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(pesan)));
  }

  void _tampilkanFormPaket(PaketModel paket, {required bool isBaru, bool isPelangganLama = false}) {
    final resiCtrl = TextEditingController(text: paket.resi);
    final namaCtrl = TextEditingController(text: paket.nama);
    final waCtrl = TextEditingController(text: paket.wa);
    final alamatCtrl = TextEditingController(text: paket.alamat);
    final codCtrl = TextEditingController(text: paket.nominalCod > 0 ? paket.nominalCod.toString() : '');
    bool isCod = paket.isCod;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isBaru
              ? (isPelangganLama ? 'Pelanggan Lama Terdeteksi' : 'Detail Paket Baru')
              : 'Edit Paket'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isPelangganLama)
                  Container(
                    padding: const EdgeInsets.all(8),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Titik GPS rumah pelanggan otomatis ditemukan dari riwayat antar!',
                      style: TextStyle(fontSize: 12, color: Colors.green, fontWeight: FontWeight.bold),
                    ),
                  ),
                TextField(controller: resiCtrl, decoration: const InputDecoration(labelText: 'No. Resi')),
                TextField(controller: namaCtrl, decoration: const InputDecoration(labelText: 'Nama Penerima')),
                TextField(
                  controller: waCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'No. WhatsApp (628...)'),
                ),
                TextField(
                  controller: alamatCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Alamat'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Paket COD'),
                  value: isCod,
                  onChanged: (val) => setDialogState(() => isCod = val),
                ),
                if (isCod)
                  TextField(
                    controller: codCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Nominal COD (Rp)'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  paket.resi = resiCtrl.text.trim();
                  paket.nama = namaCtrl.text.trim();
                  String waInput = waCtrl.text.trim();
                  if (waInput.startsWith('0')) waInput = '62${waInput.substring(1)}';
                  paket.wa = waInput;
                  paket.alamat = alamatCtrl.text.trim();
                  paket.isCod = isCod;
                  paket.nominalCod = isCod ? (int.tryParse(codCtrl.text) ?? 0) : 0;

                  if (isBaru) {
                    daftarPaket.add(paket);
                  }
                });
                _simpanDataLokal();
                Navigator.pop(ctx);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sisaPaket = daftarPaket.where((p) => !p.terkirim).length;
    final pages = [
      _buildDaftarPaketView(),
      _buildPetaRuteView(),
      _buildLaporanDanDatabaseView(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('Kurir Pro ($sisaPaket Sisa)'),
        backgroundColor: const Color(0xFFEE4D2D),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.add_box_outlined),
            tooltip: 'Input Manual',
            onPressed: () => _tampilkanFormPaket(
              PaketModel(resi: '', nama: '', wa: '', alamat: ''),
              isBaru: true,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.alt_route),
            tooltip: 'Urutkan Rute Terdekat',
            onPressed: _urutkanRuteTerdekat,
          ),
        ],
      ),
      body: pages[_selectedIndex],
      floatingActionButton: _selectedIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _scanResiKamera,
              backgroundColor: const Color(0xFFEE4D2D),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan Resi'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.local_shipping), label: 'Paket'),
          NavigationDestination(icon: Icon(Icons.map), label: 'Peta Rute'),
          NavigationDestination(icon: Icon(Icons.analytics), label: 'COD & Sync'),
        ],
      ),
    );
  }

  Widget _buildDaftarPaketView() {
    final filtered = daftarPaket.where((p) {
      final q = kataKunciCari.toLowerCase();
      return p.nama.toLowerCase().contains(q) ||
          p.resi.toLowerCase().contains(q) ||
          p.alamat.toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: TextField(
            decoration: InputDecoration(
              hintText: 'Cari nama, resi, atau alamat...',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
            onChanged: (val) => setState(() => kataKunciCari = val),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('Belum ada paket. Tekan "Scan Resi" untuk mulai.'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 85, left: 8, right: 8),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final p = filtered[index];
                    final nomorUrut = daftarPaket.indexOf(p) + 1;
                    final punyaTitik = p.lat != null && p.lng != null;

                    return Card(
                      color: p.terkirim ? Colors.grey.shade200 : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: p.terkirim
                                      ? Colors.grey
                                      : (punyaTitik ? Colors.green : Colors.orange),
                                  child: Text('$nomorUrut',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(p.nama,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                      Text('Resi: ${p.resi}',
                                          style: const TextStyle(fontSize: 12, color: Colors.grey)),
                                    ],
                                  ),
                                ),
                                if (p.isCod)
                                  Chip(
                                    label: Text(
                                      p.nominalCod > 0 ? formatRupiah.format(p.nominalCod) : 'COD',
                                      style: const TextStyle(color: Colors.white, fontSize: 11),
                                    ),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.edit, size: 18),
                                  onPressed: () => _tampilkanFormPaket(p, isBaru: false),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(p.alamat, maxLines: 2, overflow: TextOverflow.ellipsis),
                            const Divider(),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: punyaTitik
                                      ? () => launchUrl(
                                          Uri.parse(
                                              'https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}'),
                                          mode: LaunchMode.externalApplication)
                                      : null,
                                  icon: const Icon(Icons.navigation, size: 16),
                                  label: const Text('Maps'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: p.wa.isNotEmpty
                                      ? () {
                                          final pesan = Uri.encodeComponent(
                                              'Halo Kak ${p.nama}, paket resi ${p.resi} akan diantar hari ini. Mohon kirim Share Lokasi (Shareloc) agar pengantaran lebih cepat. Terima kasih.');
                                          launchUrl(Uri.parse('https://wa.me/${p.wa}?text=$pesan'),
                                              mode: LaunchMode.externalApplication);
                                        }
                                      : null,
                                  icon: const Icon(Icons.chat, size: 16),
                                  label: const Text('Minta Shareloc'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final clipData = await Clipboard.getData('text/plain');
                                    if (clipData?.text != null) {
                                      await _prosesLinkShareloc(p, clipData!.text!);
                                    }
                                  },
                                  icon: const Icon(Icons.add_location_alt, size: 16),
                                  label: const Text('Paste Loc'),
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green, foregroundColor: Colors.white),
                                  onPressed: () async {
                                    await _ambilLokasiKurir();
                                    setState(() {
                                      p.terkirim = !p.terkirim;
                                      if (p.terkirim) {
                                        p.waktuSelesai = DateFormat('HH:mm').format(DateTime.now());
                                        p.lat ??= posisiKurir.latitude;
                                        p.lng ??= posisiKurir.longitude;
                                        String kunciSync =
                                            p.wa.isNotEmpty ? p.wa : p.nama.toLowerCase().trim();
                                        databasePelanggan[kunciSync] = {
                                          'nama': p.nama,
                                          'wa': p.wa,
                                          'lat': p.lat!,
                                          'lng': p.lng!,
                                        };
                                      }
                                    });
                                    await _simpanDataLokal();
                                  },
                                  icon: Icon(p.terkirim ? Icons.undo : Icons.check, size: 16),
                                  label: Text(p.terkirim ? 'Batal' : 'Selesai'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPetaRuteView() {
    final titikPaket = daftarPaket.where((p) => p.lat != null && p.lng != null && !p.terkirim).toList();
    final List<LatLng> garisRute = [
      posisiKurir,
      ...titikPaket.map((p) => LatLng(p.lat!, p.lng!)),
    ];

    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: titikPaket.isNotEmpty
                ? LatLng(titikPaket.first.lat!, titikPaket.first.lng!)
                : posisiKurir,
            initialZoom: 13.5,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.kurirpro.app',
            ),
            PolylineLayer(
              polylines: [
                Polyline(
                  points: garisRute,
                  strokeWidth: 4.0,
                  color: const Color(0xFFEE4D2D),
                ),
              ],
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: posisiKurir,
                  width: 45,
                  height: 45,
                  child: const Icon(Icons.delivery_dining, color: Colors.blue, size: 40),
                ),
                ...List.generate(titikPaket.length, (i) {
                  final p = titikPaket[i];
                  return Marker(
                    point: LatLng(p.lat!, p.lng!),
                    width: 42,
                    height: 42,
                    child: GestureDetector(
                      onTap: () => launchUrl(
                        Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}'),
                        mode: LaunchMode.externalApplication,
                      ),
                      child: CircleAvatar(
                        backgroundColor: const Color(0xFFEE4D2D),
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ],
        ),
        Positioned(
          bottom: 16,
          right: 16,
          child: FloatingActionButton.extended(
            onPressed: _urutkanRuteTerdekat,
            backgroundColor: const Color(0xFFEE4D2D),
            foregroundColor: Colors.white,
            icon: const Icon(Icons.alt_route),
            label: Text('Urutkan (${titikPaket.length} Titik)'),
          ),
        ),
      ],
    );
  }

  Widget _buildLaporanDanDatabaseView() {
    final totalPaket = daftarPaket.length;
    final terkirim = daftarPaket.where((p) => p.terkirim).length;
    final totalCodTerkumpul = daftarPaket
        .where((p) => p.isCod && p.terkirim)
        .fold(0, (sum, item) => sum + item.nominalCod);
    final sisaCod = daftarPaket
        .where((p) => p.isCod && !p.terkirim)
        .fold(0, (sum, item) => sum + item.nominalCod);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Ringkasan Pengantaran Hari Ini',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const Divider(),
                Text('Total Paket: $totalPaket | Terkirim: $terkirim | Sisa: ${totalPaket - terkirim}'),
                const SizedBox(height: 8),
                Text('Uang COD Terkumpul: ${formatRupiah.format(totalCodTerkumpul)}',
                    style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                Text('Sisa Tagihan COD: ${formatRupiah.format(sisaCod)}'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Database Koordinat Pelanggan (${databasePelanggan.length} Alamat)',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                const Text(
                  'Setiap pelanggan yang pernah diantar atau mengirim Shareloc otomatis tersimpan di sini untuk scan berikutnya.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: jsonEncode(databasePelanggan)));
                        _notif('Backup database pelanggan disalin ke Clipboard!');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Salin Backup DB'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final clip = await Clipboard.getData('text/plain');
                        if (clip?.text != null) {
                          try {
                            final decoded = jsonDecode(clip!.text!) as Map<String, dynamic>;
                            setState(() {
                              decoded.forEach((k, v) {
                                databasePelanggan[k] = Map<String, dynamic>.from(v);
                              });
                            });
                            await _simpanDataLokal();
                            _notif('Berhasil memulihkan ${decoded.length} titik pelanggan!');
                          } catch (_) {
                            _notif('Format teks backup tidak valid.');
                          }
                        }
                      },
                      icon: const Icon(Icons.restore),
                      label: const Text('Restore DB'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
          onPressed: () {
            setState(() => daftarPaket.clear());
            _simpanDataLokal();
            _notif('Daftar paket harian dibersihkan (Database pelanggan tetap aman).');
          },
          icon: const Icon(Icons.delete_sweep),
          label: const Text('Reset Daftar Paket Harian (Mulai Hari Baru)'),
        ),
      ],
    );
  }
}
