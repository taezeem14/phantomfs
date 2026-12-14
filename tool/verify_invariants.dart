import 'dart:io';

/// Verifies PhantomFS hard architectural and security invariants.
///
/// Usage:
///   dart run tool/verify_invariants.dart
///   dart run tool/verify_invariants.dart --check-coverage [minPercent]
void main(List<String> args) {
  final failures = <String>[];

  _checkPureDartCore(failures);
  _checkAndroidManifest(failures);
  _checkWorkflows(failures);

  if (args.contains('--check-coverage')) {
    final idx = args.indexOf('--check-coverage');
    final minPercent =
        (idx + 1 < args.length ? double.tryParse(args[idx + 1]) : null) ?? 90.0;
    _checkCoreCoverage(failures, minPercent);
  }

  if (failures.isNotEmpty) {
    stderr.writeln('PhantomFS invariant check FAILED:');
    for (final failure in failures) {
      stderr.writeln('  [FAIL] $failure');
    }
    exitCode = 1;
    return;
  }

  stdout.writeln('All PhantomFS architectural & security invariants PASSED.');
}

void _checkPureDartCore(List<String> failures) {
  final coreDir = Directory('lib/core');
  if (!coreDir.existsSync()) {
    failures.add('lib/core directory is missing.');
    return;
  }

  final forbidden = <RegExp>[
    RegExp(r'''import\s+['"]package:flutter/'''),
    RegExp(r'''import\s+['"]dart:io['"]'''),
    RegExp(r'''import\s+['"]dart:ui['"]'''),
  ];

  final files = coreDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  var checkedCount = 0;
  for (final file in files) {
    checkedCount++;
    final content = file.readAsStringSync();
    for (final pattern in forbidden) {
      if (pattern.hasMatch(content)) {
        failures.add(
          'Forbidden import matching ${pattern.pattern} in ${file.path}',
        );
      }
    }
  }

  if (checkedCount == 0) {
    failures.add('No Dart source files found under lib/core/.');
  } else {
    stdout.writeln(
      '[OK] Pure-Dart core verified across $checkedCount files in lib/core/.',
    );
  }
}

void _checkAndroidManifest(List<String> failures) {
  final manifest = File('android/app/src/main/AndroidManifest.xml');
  if (!manifest.existsSync()) {
    failures.add('android/app/src/main/AndroidManifest.xml is missing.');
    return;
  }

  final xml = manifest.readAsStringSync();
  final internetLines = xml
      .split('\n')
      .where((line) => line.contains('android.permission.INTERNET'))
      .toList();

  for (final line in internetLines) {
    if (!line.contains('tools:node="remove"')) {
      failures.add(
        'Main AndroidManifest.xml declares INTERNET permission without tools:node="remove": $line',
      );
    }
  }

  if (!xml.contains('android:allowBackup="false"')) {
    failures.add(
      'Main AndroidManifest.xml must declare android:allowBackup="false".',
    );
  }

  stdout.writeln(
    '[OK] Main AndroidManifest.xml verified (zero active INTERNET permission, allowBackup=false).',
  );
}

void _checkWorkflows(List<String> failures) {
  final wfDir = Directory('.github/workflows');
  if (!wfDir.existsSync()) {
    failures.add('.github/workflows directory is missing.');
    return;
  }

  final yamlFiles = wfDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
      .toList();

  for (final wf in yamlFiles) {
    final name = wf.uri.pathSegments.last.toLowerCase();
    final content = wf.readAsStringSync();
    if (name.contains('nightly') || content.contains('schedule:')) {
      failures.add('Disallowed nightly/cron workflow detected: ${wf.path}');
    }
  }

  stdout.writeln(
    '[OK] GitHub Actions workflows verified (${yamlFiles.length} workflow(s), zero nightly/cron schedules).',
  );
}

void _checkCoreCoverage(List<String> failures, double minPercent) {
  final lcov = File('coverage/lcov.info');
  if (!lcov.existsSync()) {
    failures.add(
      'coverage/lcov.info not found. Run `flutter test --coverage`.',
    );
    return;
  }

  var inCoreFile = false;
  var totalLines = 0;
  var hitLines = 0;

  for (final rawLine in lcov.readAsLinesSync()) {
    final line = rawLine.trim();
    if (line.startsWith('SF:')) {
      final path = line.substring(3).replaceAll('\\', '/');
      inCoreFile = path.contains('lib/core/');
    } else if (line == 'end_of_record') {
      inCoreFile = false;
    } else if (inCoreFile && line.startsWith('DA:')) {
      final parts = line.substring(3).split(',');
      if (parts.length >= 2) {
        totalLines++;
        final hits = int.tryParse(parts[1]) ?? 0;
        if (hits > 0) hitLines++;
      }
    }
  }

  if (totalLines == 0) {
    failures.add('No lib/core/ lines recorded in coverage/lcov.info.');
    return;
  }

  final pct = (hitLines / totalLines) * 100.0;
  stdout.writeln(
    '[INFO] lib/core/ line coverage: ${pct.toStringAsFixed(2)}% ($hitLines/$totalLines lines).',
  );
  if (pct < minPercent) {
    failures.add(
      'lib/core/ coverage ${pct.toStringAsFixed(2)}% is below required ${minPercent.toStringAsFixed(1)}%.',
    );
  } else {
    stdout.writeln('[OK] lib/core/ coverage meets >= $minPercent% gate.');
  }
}
