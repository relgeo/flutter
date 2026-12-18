import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart' as flutter;
import 'package:relgeo_flutter/src/mcp/mcp_server.dart';
import 'package:relgeo_flutter/src/ui/workbench_document_session.dart';
import 'package:relgeo_flutter/src/ui/workbench_editor_controller.dart';
import 'package:relgeo_flutter/src/ui/workbench_import_diagnostics.dart';
import 'package:relgeo_mcp/relgeo_mcp.dart' as mcp;
import 'package:yaml/yaml.dart';

import 'support/shared_fixture.dart';

// Bypass the Flutter test binding's fake HTTP client for loopback requests.
class _NativeHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  if (!hasSharedFixtures()) {
    test(
      'Boolean MCP HTTP diagnostics require workspace fixtures',
      () {},
      skip: 'Stage canonical workspace fixtures.',
    );
    return;
  }

  test(
    'HTTP active-document resource reports real Boolean diagnostics',
    () async {
      final validSource = loadSharedFixtureText(
        '34-v05-boolean-default-multi.yaml',
      );
      final session = WorkbenchDocumentSession(
        initialSource: validSource,
        documentId: 'boolean-http-test',
      );
      final editor = WorkbenchEditorController.fromText(validSource);
      editor.addListener(() => session.updateSource(editor.text));

      // Exercise the same compiler and diagnostic projection used by the
      // workbench, while keeping this transport test independent of UI timing.
      final bridge = flutter.WorkbenchAgentBridge(
        session: session,
        editor: editor,
        diagnostics: () {
          Object? failure;
          try {
            final document = loadYaml(session.source) as Map;
            flutter.resolveGeometry(document, flutter.ResolveOptions());
          } on flutter.SceneContractException catch (error) {
            failure = error;
          }
          return WorkbenchImportDiagnostics.fromErrors(
            compilerError: failure?.toString(),
            compilerException: failure,
            sourceRevision: session.revision.toString(),
          );
        },
      );
      final client = HttpOverrides.runZoned(
        HttpClient.new,
        createHttpClient: (context) =>
            _NativeHttpOverrides().createHttpClient(context),
      );
      RelGeoMcpDesktopServer? server;
      try {
        server = await RelGeoMcpDesktopServer.start(bridge: bridge);

        Future<Map<String, dynamic>> post(
          Map<String, Object?> message, {
          bool initialized = true,
        }) async {
          final request = await client.postUrl(Uri.parse(server!.endpoint));
          request.headers
            ..contentType = ContentType.json
            ..set(
              HttpHeaders.acceptHeader,
              'application/json, text/event-stream',
            )
            ..set(HttpHeaders.authorizationHeader, 'Bearer ${server.token}');
          if (initialized) {
            request.headers.set(
              'MCP-Protocol-Version',
              mcp.RelGeoMcpJsonRpcRouter.protocolVersion,
            );
          }
          request.write(jsonEncode(message));
          final response = await request.close();
          final body = await utf8.decoder.bind(response).join();
          expect(
            response.statusCode,
            message.containsKey('id') ? HttpStatus.ok : HttpStatus.accepted,
            reason: body,
          );
          return body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(body) as Map<String, dynamic>;
        }

        await post(<String, Object?>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': <String, Object?>{
            'protocolVersion': mcp.RelGeoMcpJsonRpcRouter.protocolVersion,
          },
        }, initialized: false);
        await post(<String, Object?>{
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        }, initialized: false);

        var requestId = 1;
        Future<dynamic> readResource(String uri) async {
          final response = await post(<String, Object?>{
            'jsonrpc': '2.0',
            'id': ++requestId,
            'method': 'resources/read',
            'params': <String, Object?>{'uri': uri},
          });
          expect(response, isNot(contains('error')), reason: '$response');
          final content =
              (response['result']['contents'] as List).single as Map;
          expect(content['uri'], uri);
          expect(content['mimeType'], 'application/json');
          return jsonDecode(content['text'] as String);
        }

        const diagnosticUri = 'relgeo://document/active/diagnostics';
        expect(await readResource(diagnosticUri), isEmpty);
        final cases = <String, (String, String)>{
          '40-v05-runtime-boolean-pick-out-of-range.yaml': (
            'INVALID_COLLECTION_ACCESS',
            'objects.picked.result.pick',
          ),
          '46-v05-runtime-boolean-self-intersecting-closed-shape.yaml': (
            'SELF_INTERSECTING_PATH',
            'objects.bowtie',
          ),
          '47-v05-runtime-boolean-hole-boundary-touch.yaml': (
            'HOLE_OUTSIDE_BOUNDARY',
            'objects.panel.holes[0]',
          ),
          '48-v05-runtime-boolean-hole-near-tangent.yaml': (
            'HOLE_OUTSIDE_BOUNDARY',
            'objects.panel.holes[0]',
          ),
          '53-v05-runtime-boolean-self-intersecting-hole.yaml': (
            'SELF_INTERSECTING_PATH',
            'objects.panel.holes[0]',
          ),
        };
        for (final entry in cases.entries) {
          editor.applyAgentSource(loadSharedFixtureText(entry.key));
          final revision = session.revision;
          final diagnostics = await readResource(diagnosticUri) as List;
          expect(diagnostics, hasLength(1), reason: entry.key);
          final diagnostic = diagnostics.single as Map;
          expect(diagnostic['code'], entry.value.$1, reason: entry.key);
          expect(diagnostic['path'], entry.value.$2, reason: entry.key);
          expect(diagnostic['phase'], 'resolve', reason: entry.key);
          expect(diagnostic['severity'], 'error', reason: entry.key);
          expect(diagnostic['sourceRevision'], revision.toString());
          expect(
            session.revision,
            revision,
            reason: 'Read must not edit source',
          );
        }
        editor.applyAgentSource(validSource);
        expect(await readResource(diagnosticUri), isEmpty);
      } finally {
        await server?.stop();
        client.close(force: true);
        editor.dispose();
        session.dispose();
      }
    },
  );
}
