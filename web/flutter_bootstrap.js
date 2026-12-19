{{flutter_js}}
{{flutter_build_config}}

// Minden build saját verziószámot kap a main.dart.js címében, így a böngésző
// gyorsítótára nem adhat régi verziót telepítés után.
_flutter.buildConfig.builds.forEach(function (b) {
  b.mainJsPath = b.mainJsPath + '?v={{flutter_service_worker_version}}';
});

// Service worker nélküli betöltés.
_flutter.loader.load();
