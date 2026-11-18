import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

// Android emulator -> host Mac backend.
// iOS simulator -> localhost backend.
String get apiBaseUrl {
  if (Platform.isAndroid) {
    return 'http://10.0.2.2:8000';
  }
  return 'http://127.0.0.1:8000';
}

void main() {
  runApp(const GeoPostApp());
}

class GeoPostApp extends StatelessWidget {
  const GeoPostApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GEOPOST AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0866E8),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F8FC),
      ),
      home: const WelcomeScreen(),
    );
  }
}

// --------------------------------------------------
// WELCOME SCREEN
// --------------------------------------------------

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xFF061B49),
              Color(0xFF0877E8),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                const Icon(
                  Icons.location_on,
                  size: 75,
                  color: Colors.white,
                ),
                const SizedBox(height: 20),
                const Text(
                  'GEOPOST AI',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Find Every Home.\nSimplify Every Delivery.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'A smarter digital address system for accurate '
                  'house location and last-mile delivery.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 15,
                    height: 1.5,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RegistrationScreen(),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0866E8),
                    ),
                    child: const Text(
                      'Get Started',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Center(
                  child: Text(
                    'GEOPOST AI • Digital Address Intelligence',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------
// CITIZEN REGISTRATION SCREEN
// --------------------------------------------------

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() =>
      _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();

  final nameController = TextEditingController();
  final mobileController = TextEditingController();
  final houseController = TextEditingController();
  final addressController = TextEditingController();
  final landmarkController = TextEditingController();

  Position? currentPosition;
  LatLng? confirmedHouseLocation;

  bool capturingLocation = false;

  @override
  void dispose() {
    nameController.dispose();
    mobileController.dispose();
    houseController.dispose();
    addressController.dispose();
    landmarkController.dispose();
    super.dispose();
  }

  // ------------------------------------------------
  // CAPTURE GPS
  // ------------------------------------------------

  Future<void> captureLocation() async {
    setState(() => capturingLocation = true);

    try {
      bool serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        throw Exception(
          'Please enable location services on your device.',
        );
      }

      LocationPermission permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(
          'Location permission was not granted.',
        );
      }

      Position position =
          await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      setState(() {
        currentPosition = position;
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('GPS location captured successfully.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    } finally {
      if (mounted) {
        setState(() => capturingLocation = false);
      }
    }
  }

  // ------------------------------------------------
  // OPEN HOUSE LOCATION MAP
  // ------------------------------------------------

  Future<void> openHouseMap() async {
    final result = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => HouseMapScreen(
          initialLocation: confirmedHouseLocation ??
              (currentPosition != null
                  ? LatLng(
                      currentPosition!.latitude,
                      currentPosition!.longitude,
                    )
                  : const LatLng(10.8505, 76.2711)),
        ),
      ),
    );

    if (result != null) {
      setState(() {
        confirmedHouseLocation = result;
      });
    }
  }

  // ------------------------------------------------
  // REVIEW REGISTRATION
  // ------------------------------------------------

  void reviewRegistration() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (confirmedHouseLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please select and confirm your house entrance on the map.',
          ),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Review Registration'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                reviewRow('Name', nameController.text),
                reviewRow('Mobile', mobileController.text),
                reviewRow('House', houseController.text),
                reviewRow('Address', addressController.text),
                reviewRow('Landmark', landmarkController.text),
                reviewRow(
                  'Latitude',
                  confirmedHouseLocation!.latitude.toStringAsFixed(7),
                ),
                reviewRow(
                  'Longitude',
                  confirmedHouseLocation!.longitude.toStringAsFixed(7),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Edit'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(dialogContext);

                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Review completed. Backend registration '
                      'will be connected in the next step.',
                    ),
                  ),
                );
              },
              child: const Text('Confirm'),
            ),
          ],
        );
      },
    );
  }

  Widget reviewRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(value),
        ],
      ),
    );
  }

  Widget buildField({
    required String label,
    required String hint,
    required TextEditingController controller,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            validator: validator ??
                (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter $label';
                  }
                  return null;
                },
            decoration: InputDecoration(
              hintText: hint,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Citizen Registration'),
        backgroundColor: Colors.white,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            buildField(
              label: 'Resident Full Name',
              hint: 'Enter your full name',
              controller: nameController,
            ),
            buildField(
              label: 'Mobile Number',
              hint: 'Enter 10-digit mobile number',
              controller: mobileController,
              keyboardType: TextInputType.phone,
              validator: (value) {
                if (value == null ||
                    !RegExp(r'^[6-9][0-9]{9}$').hasMatch(value.trim())) {
                  return 'Enter a valid 10-digit Indian mobile number';
                }
                return null;
              },
            ),
            buildField(
              label: 'House Name / Number',
              hint: 'Enter house name or number',
              controller: houseController,
            ),
            buildField(
              label: 'Full Address',
              hint: 'House number, street, locality, district',
              controller: addressController,
              maxLines: 3,
            ),
            buildField(
              label: 'Nearby Landmark',
              hint: 'Example: Near Government School',
              controller: landmarkController,
            ),

            // GPS CARD
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.my_location,
                          color: Color(0xFF0866E8),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Home GPS Location',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      currentPosition == null
                          ? 'Location not captured yet.'
                          : 'GPS: ${currentPosition!.latitude.toStringAsFixed(7)}, '
                              '${currentPosition!.longitude.toStringAsFixed(7)}\n'
                              'Accuracy: ${currentPosition!.accuracy.toStringAsFixed(1)} metres',
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed:
                            capturingLocation ? null : captureLocation,
                        icon: const Icon(Icons.gps_fixed),
                        label: Text(
                          capturingLocation
                              ? 'Capturing...'
                              : 'Capture My Location',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),

            // HOUSE ENTRANCE MAP CARD
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.home_work,
                          color: Color(0xFF0866E8),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Confirm Your House Entrance',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      confirmedHouseLocation == null
                          ? 'House entrance has not been selected.'
                          : 'Selected: '
                              '${confirmedHouseLocation!.latitude.toStringAsFixed(7)}, '
                              '${confirmedHouseLocation!.longitude.toStringAsFixed(7)}',
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: openHouseMap,
                        icon: const Icon(Icons.map),
                        label: const Text('Choose House Location on Map'),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: reviewRegistration,
                child: const Text(
                  'Review Registration',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Center(
              child: Text(
                'GEOPOST AI • Digital Address Intelligence',
                style: TextStyle(
                  color: Colors.grey,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// HOUSE LOCATION MAP + GEOAPIFY ADDRESS SEARCH
// --------------------------------------------------

class HouseMapScreen extends StatefulWidget {
  final LatLng initialLocation;

  const HouseMapScreen({
    super.key,
    required this.initialLocation,
  });

  @override
  State<HouseMapScreen> createState() => _HouseMapScreenState();
}

class _HouseMapScreenState extends State<HouseMapScreen> {
  final MapController mapController = MapController();
  final searchController = TextEditingController();

  late LatLng selectedLocation;

  List<dynamic> searchResults = [];
  bool searching = false;
  String? searchError;
  Timer? _searchDebounce;
  int _searchRequestId = 0;
  double _zoomLevel = 16;
  bool _showSearchTips = true;

  @override
  void initState() {
    super.initState();
    selectedLocation = widget.initialLocation;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchController.dispose();
    mapController.dispose();
    super.dispose();
  }

  // ------------------------------------------------
  // SEARCH ADDRESS THROUGH OUR FASTAPI BACKEND
  // ------------------------------------------------

  // Wait briefly after typing before asking the backend for suggestions.
  void onSearchTextChanged(String value) {
    _searchDebounce?.cancel();
    // Invalidate any older request so stale suggestions cannot replace newer ones.
    _searchRequestId++;

    setState(() {
      searchError = null;
      searchResults = [];
    });

    if (value.trim().length < 3) {
      setState(() => searching = false);
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 550), () {
      searchAddress();
    });
  }

  Future<void> searchAddress() async {
    final query = searchController.text.trim();

    if (query.length < 3) {
      setState(() {
        searchError = 'Enter at least 3 characters.';
        searchResults = [];
      });
      return;
    }

    final requestId = ++_searchRequestId;
    setState(() {
      searching = true;
      searchError = null;
    });

    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/geocoding/search',
      ).replace(
        queryParameters: {'q': query, 'limit': '5'},
      );

      final response = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw Exception(
          'Backend returned HTTP ${response.statusCode}: ${response.body}',
        );
      }

      final data = jsonDecode(response.body);
      final results = data['results'];

      if (results is! List) {
        throw Exception('Unexpected geocoding response.');
      }

      if (!mounted || requestId != _searchRequestId) return;

      setState(() {
        searchResults = results;
        searchError = results.isEmpty ? 'No matching places found. Try a nearby landmark or add the town/district.' : null;
        _showSearchTips = false;
      });
    } catch (e) {
      if (!mounted || requestId != _searchRequestId) return;
      setState(() {
        searchError = 'Address search failed: $e';
        searchResults = [];
      });
    } finally {
      if (mounted && requestId == _searchRequestId) {
        setState(() => searching = false);
      }
    }
  }

  void setZoom(double value) {
    final nextZoom = value.clamp(3.0, 19.0).toDouble();
    setState(() => _zoomLevel = nextZoom);
    mapController.move(mapController.camera.center, nextZoom);
  }

  void zoomIn() => setZoom(mapController.camera.zoom + 1);

  void zoomOut() => setZoom(mapController.camera.zoom - 1);

  void resetMapNorth() {
    mapController.rotate(0);
  }

  void zoomToHouse() {
    setZoom(18);
    mapController.move(selectedLocation, 18);
  }

  void centerOnSelectedPin() {
    mapController.move(selectedLocation, mapController.camera.zoom);
  }

  Future<void> copyCoordinates() async {
    final coordinates =
        '${selectedLocation.latitude.toStringAsFixed(7)}, '
        '${selectedLocation.longitude.toStringAsFixed(7)}';
    await Clipboard.setData(ClipboardData(text: coordinates));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('House coordinates copied.')),
    );
  }

  // ------------------------------------------------
  // SELECT SEARCH RESULT
  // ------------------------------------------------

  void selectSearchResult(dynamic result) {
    final lat = (result['lat'] as num).toDouble();
    final lon = (result['lon'] as num).toDouble();

    final location = LatLng(lat, lon);

    setState(() {
      selectedLocation = location;
      searchResults = [];
      searchError = null;
      searchController.text = result['formatted']?.toString() ?? '';
    });

    _searchDebounce?.cancel();
    setState(() => _zoomLevel = 17);
    mapController.move(location, 17);
  }

  // ------------------------------------------------
  // SELECT GPS LOCATION
  // ------------------------------------------------

  Future<void> goToCurrentLocation() async {
    try {
      final enabled =
          await Geolocator.isLocationServiceEnabled();

      if (!enabled) {
        throw Exception('Enable location services.');
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission denied.');
      }

      final position =
          await Geolocator.getCurrentPosition();

      final location = LatLng(
        position.latitude,
        position.longitude,
      );

      setState(() {
        selectedLocation = location;
      });

      setState(() => _zoomLevel = 17);
      mapController.move(location, 17);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select House Entrance'),
        backgroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // SEARCH BAR
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: searchController,
                        textInputAction: TextInputAction.search,
                        onChanged: onSearchTextChanged,
                        onSubmitted: (_) {
                          _searchDebounce?.cancel();
                          searchAddress();
                        },
                        decoration: InputDecoration(
                          hintText: 'Search house, street, landmark or place',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: searching
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close),
                                  onPressed: () {
                                    searchController.clear();
                                    _searchDebounce?.cancel();
                                    _searchRequestId++;
                                    setState(() {
                                      searchResults = [];
                                      searchError = null;
                                      _showSearchTips = true;
                                    });
                                  },
                                ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 55,
                      child: ElevatedButton(
                        onPressed: searchAddress,
                        child: const Text('Search'),
                      ),
                    ),
                  ],
                ),
                if (searchResults.isEmpty && searchError == null && _showSearchTips)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Try:', style: TextStyle(fontSize: 11, color: Colors.grey)),
                        ActionChip(
                          avatar: const Icon(Icons.train, size: 15),
                          label: const Text('Tirur Railway Station'),
                          onPressed: () {
                            searchController.text = 'Tirur Railway Station, Tirur, Kerala, India';
                            searchAddress();
                          },
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.location_city, size: 15),
                          label: const Text('Tirur, Kerala'),
                          onPressed: () {
                            searchController.text = 'Tirur, Kerala, India';
                            searchAddress();
                          },
                        ),
                      ],
                    ),
                  ),
                if (searchError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      searchError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                if (searchResults.isNotEmpty)
                  Container(
                    constraints: const BoxConstraints(maxHeight: 180),
                    margin: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: searchResults.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final result = searchResults[index];

                        return ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.location_on,
                            color: Color(0xFF0866E8),
                          ),
                          title: Text(
                            result['formatted']?.toString() ??
                                'Unknown place',
                          ),
                          onTap: () => selectSearchResult(result),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // MAP
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: mapController,
                  options: MapOptions(
                    initialCenter: selectedLocation,
                    initialZoom: _zoomLevel,
                    minZoom: 3,
                    maxZoom: 19,
                    onPositionChanged: (camera, hasGesture) {
                      if ((camera.zoom - _zoomLevel).abs() > 0.01 && mounted) {
                        setState(() => _zoomLevel = camera.zoom);
                      }
                    },
                    onTap: (tapPosition, point) {
                      setState(() {
                        selectedLocation = point;
                      });
                    },
                    onLongPress: (tapPosition, point) {
                      setState(() {
                        selectedLocation = point;
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('House pin moved to the selected point.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName:
                          'com.geopostai.geopost_ai',
                    ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: selectedLocation,
                          width: 55,
                          height: 55,
                          child: const Icon(
                            Icons.location_pin,
                            color: Colors.red,
                            size: 48,
                          ),
                        ),
                      ],
                    ),
                    RichAttributionWidget(
                      attributions: [
                        TextSourceAttribution(
                          '© OpenStreetMap contributors',
                        ),
                      ],
                    ),
                  ],
                ),

                // Extra map tools: zoom buttons, zoom slider, recenter and GPS.
                Positioned(
                  left: 12,
                  top: 12,
                  child: Material(
                    color: Colors.white,
                    elevation: 3,
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 190,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Map zoom', style: TextStyle(fontWeight: FontWeight.w600)),
                                Text('${_zoomLevel.toStringAsFixed(1)}x', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                              ],
                            ),
                            Slider(
                              min: 3,
                              max: 19,
                              divisions: 32,
                              value: _zoomLevel.clamp(3.0, 19.0).toDouble(),
                              onChanged: setZoom,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  top: 14,
                  child: Column(
                    children: [
                      Material(
                        color: Colors.white,
                        elevation: 3,
                        borderRadius: BorderRadius.circular(10),
                        child: Column(
                          children: [
                            IconButton(
                              tooltip: 'Zoom in',
                              onPressed: zoomIn,
                              icon: const Icon(Icons.add),
                            ),
                            const Divider(height: 1),
                            IconButton(
                              tooltip: 'Zoom out',
                              onPressed: zoomOut,
                              icon: const Icon(Icons.remove),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'centerSelectedPin',
                        tooltip: 'Center selected house pin',
                        onPressed: centerOnSelectedPin,
                        child: const Icon(Icons.center_focus_strong),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'zoomToHouse',
                        tooltip: 'Zoom to house entrance',
                        onPressed: zoomToHouse,
                        child: const Icon(Icons.home_filled),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'resetNorth',
                        tooltip: 'Reset map direction to north',
                        onPressed: resetMapNorth,
                        child: const Icon(Icons.explore),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'currentLocation',
                        tooltip: 'Go to my current location',
                        onPressed: goToCurrentLocation,
                        child: const Icon(Icons.my_location),
                      ),
                    ],
                  ),
                ),

                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Selected House Entrance',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Latitude: '
                            '${selectedLocation.latitude.toStringAsFixed(7)}',
                          ),
                          Text(
                            'Longitude: '
                            '${selectedLocation.longitude.toStringAsFixed(7)}',
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: copyCoordinates,
                              icon: const Icon(Icons.copy, size: 16),
                              label: const Text('Copy coordinates'),
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Search an address or landmark above. Tap the map to place the pin, pinch to zoom, use + / −, or drag the zoom slider. Use the home button to zoom in on your selected entrance and the compass button to face north.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                Navigator.pop(
                                  context,
                                  selectedLocation,
                                );
                              },
                              icon: const Icon(Icons.check),
                              label: const Text(
                                'Confirm House Location',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}