import 'package:flutter/material.dart';

import 'fall_detector.dart';
import 'fall_pipeline.dart';

class FallModelPage extends StatelessWidget {
  const FallModelPage({super.key, required this.pipeline});
  final FallPipeline pipeline;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fall model (on phone)')),
      body: ListenableBuilder(
        listenable: pipeline,
        builder: (context, _) {
          final p = pipeline;
          final spec = p.kind == null ? null : kFallModels[p.kind]!;
          final scheme = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Model (one at a time)',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<FallModelKind>(
                emptySelectionAllowed: true,
                segments: [
                  for (final k in FallModelKind.values)
                    ButtonSegment(value: k, label: Text(kFallModels[k]!.label)),
                ],
                selected: p.kind == null ? <FallModelKind>{} : {p.kind!},
                onSelectionChanged: p.loading
                    ? null
                    : (s) {
                        if (s.isEmpty) {
                          p.unload();
                        } else {
                          p.select(s.first);
                        }
                      },
              ),
              const SizedBox(height: 8),
              if (p.loading) const LinearProgressIndicator(),
              if (spec != null)
                Text('Loaded: ${spec.note}\n'
                    'Input 1×6×150 float32 · decision threshold '
                    '${spec.threshold}'),
              if (p.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child:
                      Text(p.error!, style: TextStyle(color: scheme.error)),
                ),
              const Divider(height: 32),
              FilledButton.tonalIcon(
                onPressed: p.kind == FallModelKind.forest ? p.runSelfTest : null,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Run self-test (forest)'),
              ),
              for (final r in p.selfTest)
                ListTile(
                  dense: true,
                  leading: Icon(r.ok ? Icons.check_circle : Icons.error,
                      color: r.ok ? Colors.green : scheme.error),
                  title: Text(r.name),
                  subtitle: Text('expected ${r.expected.toStringAsFixed(3)}  '
                      'got ${r.actual.toStringAsFixed(3)}'),
                ),
              const Divider(height: 32),
              SwitchListTile(
                title: const Text('Run on live watch data'),
                subtitle: const Text(
                    'Cuts a 3 s window around each impact (≥ 2 g) and scores it'),
                value: p.liveEnabled,
                onChanged: p.kind == null ? null : p.setLive,
              ),
              Text('Windows scored: ${p.windowsScored}   '
                  'skipped (busy): ${p.windowsSkipped}   '
                  'falls: ${p.falls}\n'
                  'Dropped BLE samples: ${p.windower.gapSamples}\n'
                  'Last: ${p.lastScore == null ? '-' : p.lastScore!.toStringAsFixed(3)}'
                  '${p.lastPeakG == null ? '' : '  (peak ${p.lastPeakG!.toStringAsFixed(2)} g)'}'),
            ],
          );
        },
      ),
    );
  }
}
