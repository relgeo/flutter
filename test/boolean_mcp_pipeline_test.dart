import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart' as flutter;
import 'package:relgeo_mcp/relgeo_mcp.dart' as mcp;

import 'support/shared_fixture.dart';

void main() {
  if (!hasSharedFixtures()) {
    test(
      'Boolean MCP integration requires workspace fixtures',
      () {},
      skip: 'Stage canonical workspace fixtures.',
    );
    return;
  }

  test(
    'MCP producer adapter preserves real Flutter Boolean diagnostics',
    () async {
      final matrix =
          jsonDecode(
                sharedFixtureFile(
                  'boolean-matrix',
                  'cases.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      const provenance = mcp.McpProvenance(
        source: mcp.McpProvenanceSource.core,
        sourceUrl: 'https://github.com/relgeo/flutter',
        specVersion: '0.5',
        revision: 'local-flutter-test-resolver',
      );
      const identity = mcp.McpLanguageServiceIdentity(
        documentId: 'boolean-matrix',
        version: 1,
        requestId: 'validate',
        specVersion: '0.5',
      );
      const context = mcp.McpSharedAuthoringContext(
        identity: identity,
        sourceKind: mcp.SourceArtifactKind.proposal,
      );

      // This test supplies a real resolver-backed producer to the MCP adapter.
      // A deployed host must still provide its own validation handler.
      final pipeline = mcp.McpAuthoringPipeline.fromProducers(
        producerValidateSource: (input, _) {
          final document = jsonDecode(input.source) as Map<String, dynamic>;
          final diagnostics = <mcp.McpProducerDiagnostic>[];
          try {
            flutter.resolveGeometry(
              document,
              flutter.ResolveOptions(mode: 'validate'),
            );
          } on flutter.SceneContractException catch (error) {
            diagnostics.add(
              mcp.McpProducerDiagnostic(
                code: error.code,
                message: error.message,
                severity: mcp.DiagnosticSeverity.error,
                origin: mcp.McpProvenanceSource.core,
                phase: error.phase,
                path: error.path,
                provenance: provenance,
              ),
            );
          }
          return mcp.McpProducerValidationResult(
            source: input.source,
            sourceKind: input.sourceKind,
            valid: diagnostics.isEmpty,
            specVersion: input.specVersion,
            provenance: provenance,
            diagnostics: diagnostics,
            identity: identity,
          );
        },
        producerCompleteSource: (_, _) =>
            const mcp.McpProducerCompletionResult(items: []),
        renderSource: (_, _) => throw StateError('not used'),
        mapDomainError: (_, _) => throw StateError('not used'),
      );

      for (final raw in matrix['validation'] as List) {
        final item = raw as Map<String, dynamic>;
        final operation = item['operation'] as String;
        final relation = item['relation'] as String;
        final toolX = relation == 'identical'
            ? 0
            : relation == 'disjoint'
            ? 30
            : 5;
        final source = jsonEncode({
          'version': 0.5,
          'scene': {'unit': matrix['unit']},
          'objects': {
            'base': {
              'type': 'rect',
              'size': [10, 10],
              'place': {
                'center': [0, 0],
              },
            },
            'tool': {
              'type': 'rect',
              'size': [10, 10],
              'place': {
                'center': [toolX, 0],
              },
            },
            'result': {
              'type': 'boolean',
              'operation': operation,
              if (operation == 'subtract') ...{
                'base': 'base',
                'tools': ['tool'],
              } else
                'shapes': ['base', 'tool'],
              'result': item['result'],
            },
          },
        });
        final result = await pipeline.validate(
          mcp.ValidateSourceInput(
            source: source,
            sourceKind: context.sourceKind,
            validationTarget: mcp.McpValidationTarget.semantic,
            identity: identity,
          ),
          context,
        );
        final label = '$operation.${item['id']}';
        final field = item['field'] as String;
        expect(result.valid, isFalse, reason: label);
        expect(result.identity, identity, reason: label);
        expect(result.diagnostics, hasLength(1), reason: label);
        final diagnostic = result.diagnostics.single;
        expect(diagnostic.code, item['code'], reason: label);
        expect(diagnostic.phase, item['phase'], reason: label);
        expect(
          diagnostic.path,
          'objects.result${field.isEmpty ? '' : '.$field'}',
          reason: label,
        );
        expect(diagnostic.provenance, provenance, reason: label);
      }

      final manifest =
          jsonDecode(sharedFixtureFile('', 'manifest.json').readAsStringSync())
              as Map<String, dynamic>;
      final paths = <String, String>{
        '19': 'objects.empty',
        '40': 'objects.picked.result.pick',
        '41': 'objects.panel.holes[0]',
        '42': 'objects.panel.holes[0]',
        '43': 'objects.panel.holes[0]',
        '44': 'objects.panel.holes[0]',
        '45': 'objects.flat',
        '46': 'objects.bowtie',
        '47': 'objects.panel.holes[0]',
        '48': 'objects.panel.holes[0]',
        '49': 'objects.panel.holes[0]',
        '51': 'objects.picked.result.pick',
        '53': 'objects.panel.holes[0]',
      };
      var checked = 0;
      for (final raw in manifest['fixtures'] as List) {
        final item = raw as Map<String, dynamic>;
        final path = item['path'] as String;
        final name = path.split('/').last;
        final expectedPath = paths[name.split('-').first];
        if (expectedPath == null) continue;
        checked++;
        final source = jsonEncode(loadSharedFixture(name));
        final result = await pipeline.validate(
          mcp.ValidateSourceInput(
            source: source,
            sourceKind: context.sourceKind,
            validationTarget: mcp.McpValidationTarget.semantic,
            identity: identity,
          ),
          context,
        );
        expect(result.valid, isFalse, reason: name);
        expect(result.diagnostics, hasLength(1), reason: name);
        final diagnostic = result.diagnostics.single;
        expect(diagnostic.code, item['expectedResolutionError'], reason: name);
        expect(diagnostic.path, expectedPath, reason: name);
        expect(diagnostic.phase, 'resolve', reason: name);
        expect(diagnostic.provenance, provenance, reason: name);
      }
      expect(checked, paths.length);
    },
  );
}
