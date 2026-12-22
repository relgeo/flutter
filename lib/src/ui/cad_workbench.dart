import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:yaml/yaml.dart';
import 'package:relgeo_mcp/relgeo_mcp.dart';
import 'package:relgeo_flutter/relgeo_flutter.dart';
import 'workbench_preferences.dart';
import 'workbench_preferences_controller.dart';
import 'workbench_display_preferences.dart';
import 'workbench_svg_export_controller.dart';
import 'relgeo_theme_extension.dart';
import 'workbench_visual_profile.dart';
import 'workbench_overlay_controller.dart';
import 'workbench_composition_shell.dart';
import 'workbench_document_controller.dart';
import 'workbench_editor_controller.dart';
import 'workbench_document_session.dart';
import '../features/workbench_feature_surfaces.dart';
import '../features/inspector/component_target_bindings.dart';
import '../features/preview/workbench_preview_target.dart';
import 'workbench_navbar.dart';
import 'workbench_commands.dart';
import 'workbench_context_menu.dart';
import 'workbench_menu_bar.dart';
import 'workbench_platform_menu_bar.dart';
import 'workbench_viewport_controller.dart';
import 'workbench_layout_controller.dart';
import 'workbench_layout_model.dart';
import 'workbench_layout_persistence.dart';
import 'workbench_layout_profiles.dart';
import 'workbench_recent_documents.dart';
import 'workbench_scene_graph.dart';
import 'workbench_document_recovery.dart';
import 'workbench_import_diagnostics.dart';
import '../mcp/mcp_server.dart';

class CADWorkbenchPage extends StatefulWidget {
  const CADWorkbenchPage({
    super.key,
    this.initialDsl,
    this.themePreference,
    this.showInWindowMenu,
    this.onNewDocument,
    this.onOpenDocument,
    this.onSaveDocument,
    this.onSaveAsDocument,
    this.onSaveDocumentWithResult,
    this.onCloseDocument,
    this.onQuitApplication,
    this.onConfirmDiscardChanges,
    this.onDocumentDirtyChanged,
    this.fileService,
    this.onThemePreferenceChanged,
    this.onResetThemePreference,
    this.workbenchProfileId = 'cad',
    this.onWorkbenchProfileChanged,
    this.onResetWorkbenchPreferences,
  });

  final String? initialDsl;
  final RelGeoThemePreference? themePreference;
  final bool? showInWindowMenu;
  final VoidCallback? onNewDocument;
  final VoidCallback? onOpenDocument;
  final VoidCallback? onSaveDocument;
  final VoidCallback? onSaveAsDocument;
  final WorkbenchDocumentSaveHandler? onSaveDocumentWithResult;
  final VoidCallback? onCloseDocument;
  final VoidCallback? onQuitApplication;
  final Future<bool> Function()? onConfirmDiscardChanges;
  final ValueChanged<bool>? onDocumentDirtyChanged;
  final WorkbenchFileService? fileService;
  final ValueChanged<RelGeoThemePreference>? onThemePreferenceChanged;
  final VoidCallback? onResetThemePreference;
  final String workbenchProfileId;
  final ValueChanged<String>? onWorkbenchProfileChanged;
  final Future<void> Function()? onResetWorkbenchPreferences;

  @override
  State<CADWorkbenchPage> createState() => _CADWorkbenchPageState();
}

class _CADWorkbenchPageState extends State<CADWorkbenchPage> {
  late final WorkbenchEditorController _editorController;
  late final WorkbenchDocumentSession _documentSession;

  // Compile state
  final WorkbenchDocumentController _documentController =
      WorkbenchDocumentController();

  // Temporary compatibility façade while the remaining page composition is
  // being decomposed. The source of truth is the document controller.
  String? get _yamlError => _documentController.yamlError;
  set _yamlError(String? value) => _documentController.setYamlError(value);
  String? get _compilerError => _documentController.compilerError;
  set _compilerError(String? value) =>
      _documentController.setCompilerError(value);
  ResolvedScene? get _scene => _documentController.scene;
  set _scene(ResolvedScene? value) => _documentController.setScene(value);
  Map<String, double> get _paramValues => _documentController.paramValues;
  set _paramValues(Map<String, double> value) =>
      _documentController.setParamValues(value);
  Map<String, dynamic> get _paramOverrides =>
      _documentController.paramOverrides;
  set _paramOverrides(Map<String, dynamic> value) =>
      _documentController.setParamOverrides(value);
  Map<String, Map<String, dynamic>> get _profiles =>
      _documentController.profiles;
  set _profiles(Map<String, Map<String, dynamic>> value) =>
      _documentController.setProfiles(value);
  String? get _activeProfile => _documentController.activeProfile;
  set _activeProfile(String? value) =>
      _documentController.setActiveProfile(value);
  String? get _selectedSheetId => _documentController.selectedSheetId;
  set _selectedSheetId(String? value) =>
      _documentController.setSelectedSheetId(value);
  LengthUnit get _targetUnit => _documentController.targetUnit;
  set _targetUnit(LengthUnit value) => _documentController.setTargetUnit(value);

  // Viewport navigation
  final WorkbenchViewportController _viewportController =
      WorkbenchViewportController();

  // Overlay state boundary
  final WorkbenchOverlayController _overlayController =
      WorkbenchOverlayController();
  final WorkbenchPreferencesController _preferencesController =
      WorkbenchPreferencesController();
  WorkbenchDisplayPreferences _displayPreferences =
      const WorkbenchDisplayPreferences();
  final WorkbenchSvgExportController _svgExportController =
      WorkbenchSvgExportController();
  final WorkbenchLayoutController _layoutController =
      WorkbenchLayoutController();
  final WorkbenchLayoutPersistenceController _layoutPersistenceController =
      WorkbenchLayoutPersistenceController();
  final WorkbenchRecentDocumentsStore _recentDocumentsStore =
      const WorkbenchRecentDocumentsStore();
  final WorkbenchSelectionController _selectionController =
      WorkbenchSelectionController();
  final WorkbenchDocumentRecoveryStore _recoveryStore =
      const WorkbenchDocumentRecoveryStore();
  bool _showSceneGraph = false;
  Timer? _compileDebounce;
  final ValueNotifier<double> _zoomLevel = ValueNotifier<double>(1.0);
  RelGeoMcpDesktopServer? _mcpServer;

  String? get _documentPath => _documentSession.path;
  String? get _documentName => _documentSession.name;
  List<WorkbenchRecentDocument> _recentDocuments =
      const <WorkbenchRecentDocument>[];
  Object? _documentFileError;
  Object? _yamlDiagnosticError;
  Object? _compilerDiagnosticError;

  Future<void> _openDocumentFromFileService() async {
    final service = widget.fileService;
    if (service == null) return;

    try {
      if (service is WorkbenchDocumentFileService) {
        final document = await service.openDocumentWithIdentity();
        if (!mounted || document == null) return;
        // Ask only after a document was selected. Cancelling the picker must
        // not ask the user to discard the current work.
        if (!await _confirmDiscardChangesIfNeeded() || !mounted) return;
        _documentFileError = null;
        _loadDocument(document);
        await _recordRecentDocument(document);
        return;
      }

      final source = await service.openDocument();
      if (!mounted || source == null) return;
      if (!await _confirmDiscardChangesIfNeeded() || !mounted) return;
      _documentFileError = null;
      _documentSession.markLoaded(source: source);
      _editorController.replaceDocument(source);
      _compileDSL(source);
    } catch (error) {
      _documentFileError = error;
      _showDocumentOperationError('Open document', error);
    }
  }

  Future<void> _openRecentDocument(String path) async {
    final service = widget.fileService;
    if (service is! WorkbenchRecentDocumentFileService) return;

    try {
      final document = await service.openDocumentAtPath(path);
      if (!mounted) return;
      if (document == null) {
        await _recentDocumentsStore.remove(path);
        final remaining = await _recentDocumentsStore.load();
        if (mounted) setState(() => _recentDocuments = remaining);
        return;
      }
      if (!await _confirmDiscardChangesIfNeeded() || !mounted) return;
      _documentFileError = null;
      _loadDocument(document);
      await _recordRecentDocument(document);
    } catch (error) {
      _documentFileError = error;
      _showDocumentOperationError('Open recent document', error);
    }
  }

  void _loadDocument(WorkbenchDocumentFile document) {
    _documentFileError = null;
    _documentSession.markLoaded(
      source: document.source,
      path: document.path,
      name: document.name,
    );
    _editorController.replaceDocument(document.source);
    unawaited(_recoveryStore.clear());
    _selectionController.clear();
    _compileDSL(document.source);
  }

  Future<void> _createNewDocument() async {
    if (!await _confirmDiscardChangesIfNeeded()) return;
    _documentFileError = null;
    _documentSession.markLoaded(source: _newDocumentDSL);
    _editorController.replaceDocument(_newDocumentDSL);
    unawaited(_recoveryStore.clear());
    _selectionController.clear();
    _compileDSL(_newDocumentDSL);
  }

  Future<void> _saveDocumentToFileService({required bool saveAs}) async {
    final service = widget.fileService;
    if (service == null) return;
    try {
      if (service is WorkbenchDocumentFileService) {
        final saved = await service.saveDocumentWithIdentity(
          _editorController.text,
          saveAs: saveAs,
          currentPath: _documentPath,
          currentName: _documentName,
        );
        if (saved != null && mounted) {
          _documentFileError = null;
          _documentSession.markSaved(
            source: saved.source,
            path: saved.path,
            name: saved.name,
          );
          unawaited(_recoveryStore.clear());
          await _recordRecentDocument(saved);
        }
        return;
      }

      final saved = await service.saveDocument(
        _editorController.text,
        saveAs: saveAs,
      );
      if (saved && mounted) {
        _documentFileError = null;
        _documentSession.markSaved(
          source: _editorController.text,
          path: _documentPath,
          name: _documentName,
        );
        unawaited(_recoveryStore.clear());
        if (_documentPath != null && _documentName != null) {
          await _recordRecentDocument(
            WorkbenchDocumentFile(
              source: _editorController.text,
              path: _documentPath,
              name: _documentName,
            ),
          );
        }
      }
    } catch (error) {
      _documentFileError = error;
      _showDocumentOperationError(
        saveAs ? 'Save document as' : 'Save document',
        error,
      );
    }
  }

  void _showDocumentOperationError(String operation, Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$operation failed: $error')));
  }

  Future<void> _saveDocumentWithHostResult({required bool saveAs}) async {
    final handler = widget.onSaveDocumentWithResult;
    if (handler == null) return;
    try {
      final result = await handler(
        WorkbenchDocumentSaveRequest(
          source: _editorController.text,
          saveAs: saveAs,
          currentPath: _documentPath,
          currentName: _documentName,
        ),
      );
      if (!result.saved || !mounted) return;
      final savedPath = result.path ?? _documentPath;
      final savedName = result.name ?? _documentName;
      _documentSession.markSaved(
        source: _editorController.text,
        path: savedPath,
        name: savedName,
      );
      _documentFileError = null;
      unawaited(_recoveryStore.clear());
      if (savedPath != null && savedName != null) {
        await _recordRecentDocument(
          WorkbenchDocumentFile(
            source: _editorController.text,
            path: savedPath,
            name: savedName,
          ),
        );
      }
    } catch (error) {
      _documentFileError = error;
      _showDocumentOperationError(
        saveAs ? 'Save document as' : 'Save document',
        error,
      );
    }
  }

  Future<void> _recordRecentDocument(WorkbenchDocumentFile document) async {
    final path = document.path;
    final name = document.name;
    if (path == null || path.isEmpty || name == null || name.isEmpty) return;
    await _recentDocumentsStore.record(
      WorkbenchRecentDocument(path: path, name: name),
    );
    final recent = await _recentDocumentsStore.load();
    if (mounted) setState(() => _recentDocuments = recent);
  }

  Future<void> _closeDocument() async {
    if (widget.onCloseDocument != null) {
      await _runLifecycleAction(widget.onCloseDocument);
      return;
    }
    if (!await _confirmDiscardChangesIfNeeded()) return;
    _documentSession.close();
    _editorController.replaceDocument('');
    unawaited(_recoveryStore.clear());
    _selectionController.clear();
    _compileDSL('');
  }

  WorkbenchVisualProfile get _workbenchProfile =>
      WorkbenchVisualProfile.byId(widget.workbenchProfileId);

  Size get _fallbackViewportSize => Size(
    MediaQuery.of(context).size.width * 0.43,
    MediaQuery.of(context).size.height * 0.7,
  );

  ResolvedSheet? get _activeSheet => _scene != null && _selectedSheetId != null
      ? _scene!.sheets[_selectedSheetId!]
      : null;

  String _formatLength(double value) => value.toStringAsFixed(1);

  String get _activeSheetOrientation {
    final sheet = _activeSheet;
    if (sheet == null) return '';
    return sheet.width >= sheet.height ? 'LANDSCAPE' : 'PORTRAIT';
  }

  String get _activeSheetSizeLabel {
    final sheet = _activeSheet;
    if (sheet == null) return '';
    return (sheet.meta?.extra['sheetSize'] ??
            (sheet.size is String ? sheet.size : 'Custom'))
        .toString();
  }

  String get _activeSheetPhysicalTargetLabel {
    final sheet = _activeSheet;
    if (sheet == null) return '';
    return 'TARGET: $_activeSheetSizeLabel · '
        '${_formatLength(sheet.width)} × ${_formatLength(sheet.height)} '
        '${_targetUnit.name.toUpperCase()} · $_activeSheetOrientation';
  }

  String get _activeSheetViewSummaryLabel {
    final sheet = _activeSheet;
    final scene = _scene;
    if (sheet == null || scene == null) return '';

    final scaleLabels = <String>[];
    for (final placement in sheet.views) {
      final view = scene.views[placement.use];
      scaleLabels.add((view?.scale ?? '1:1').toString());
    }

    final uniqueScales = <String>[];
    for (final scale in scaleLabels) {
      if (!uniqueScales.contains(scale)) uniqueScales.add(scale);
    }

    final scalePart = uniqueScales.length == 1
        ? 'SCALE: ${uniqueScales.first}'
        : 'SCALES: ${uniqueScales.join(', ')}';

    return 'VIEWS: ${sheet.views.length} · $scalePart';
  }

  OverlayOptions _overlayFromProfile(WorkbenchVisualProfile profile) {
    return OverlayOptions(
      showAnchors: profile.behavior.showAnchors,
      showLabels: profile.behavior.showLabels,
      showBoundingBoxes: profile.behavior.showBoundingBoxes,
    );
  }

  Set<String> _hiddenRolesFromProfile(WorkbenchVisualProfile profile) {
    return Set<String>.from(profile.behavior.hiddenRoles);
  }

  void _applyBehaviorPreset(
    WorkbenchVisualProfile profile, {
    bool includeOverlay = true,
    bool includeRoleFilter = true,
  }) {
    _overlayController.applyProfile(
      overlay: _overlayFromProfile(profile),
      hiddenRoles: _hiddenRolesFromProfile(profile),
      includeOverlay: includeOverlay,
      includeRoleFilter: includeRoleFilter,
    );
  }

  Future<void> _persistWorkbenchPreferences() async {
    await _preferencesController.persist(
      workbenchProfileId: widget.workbenchProfileId,
      followProfileOverlay: _overlayController.followProfileOverlay,
      followProfileRoleFilter: _overlayController.followProfileRoleFilter,
      showAnchors: _overlayController.overlay.showAnchors,
      showLabels: _overlayController.overlay.showLabels,
      showBoundingBoxes: _overlayController.overlay.showBoundingBoxes,
      hiddenRoles: _overlayController.hiddenRoles,
    );
  }

  Future<void> _resetWorkbenchPreferences() async {
    const defaults = WorkbenchPreferencesData.defaults;
    await widget.onResetWorkbenchPreferences?.call();
    await WorkbenchDisplayPreferencesStore.clear();
    if (!mounted) return;

    setState(() {
      _displayPreferences = const WorkbenchDisplayPreferences();
    });

    _layoutController.reset();

    _overlayController.restore(
      overlay: const OverlayOptions(
        showAnchors: false,
        showLabels: false,
        showBoundingBoxes: false,
      ),
      hiddenRoles: defaults.hiddenRoles,
      followProfileOverlay: defaults.followProfileOverlay,
      followProfileRoleFilter: defaults.followProfileRoleFilter,
    );

    if (widget.onWorkbenchProfileChanged != null &&
        widget.workbenchProfileId != defaults.workbenchProfileId) {
      widget.onWorkbenchProfileChanged!(defaults.workbenchProfileId);
    } else {
      await _persistWorkbenchPreferences();
    }
  }

  void _resetDocumentParameters() {
    if (_paramValues.isEmpty) return;
    _documentController.clearParamOverrides();
    _compileDSL(_editorController.text);
  }

  void _copySourceToClipboard() {
    Clipboard.setData(ClipboardData(text: _editorController.text));
  }

  void _showAboutDialog() {
    showAboutDialog(
      context: context,
      applicationName: 'RelGeo',
      applicationVersion: 'DSL 0.5',
      applicationLegalese: 'Relation-first vector authoring',
    );
  }

  void _setFollowProfileOverlay(bool value) {
    _overlayController.setFollowProfileOverlay(
      value,
      profileOverlay: _overlayFromProfile(_workbenchProfile),
    );
    if (value) {
      final overlay = _overlayFromProfile(_workbenchProfile);
      final mode = _displayPreferences.mode;
      _setModeDisplaySettings(
        mode,
        _displayPreferences.active.copyWith(
          showAnchors: overlay.showAnchors,
          showLabels: overlay.showLabels,
          showBoundingBoxes: overlay.showBoundingBoxes,
        ),
      );
    }
    _persistWorkbenchPreferences();
  }

  void _setFollowProfileRoleFilter(bool value) {
    _overlayController.setFollowProfileRoleFilter(
      value,
      profileHiddenRoles: _hiddenRolesFromProfile(_workbenchProfile),
    );
    if (value) {
      final hiddenRoles = _hiddenRolesFromProfile(_workbenchProfile);
      final mode = _displayPreferences.mode;
      final roles = <String, bool>{..._displayPreferences.active.roles};
      for (final role in [
        'point',
        ...technicalRoles.where(
          (role) => role != 'dimension' && role != 'annotation',
        ),
      ]) {
        roles[role] = !hiddenRoles.contains(role);
      }
      _setModeDisplaySettings(
        mode,
        _displayPreferences.active.copyWith(
          roles: roles,
          showDimensions: !hiddenRoles.contains('dimension'),
          showAnnotations: !hiddenRoles.contains('annotation'),
        ),
      );
    }
    _persistWorkbenchPreferences();
  }

  void _setOverlayManual(OverlayOptions overlay) {
    _overlayController.setOverlayManual(overlay);
    final mode = _displayPreferences.mode;
    _setModeDisplaySettings(
      mode,
      _displayPreferences.active.copyWith(
        showAnchors: overlay.showAnchors,
        showLabels: overlay.showLabels,
        showBoundingBoxes: overlay.showBoundingBoxes,
      ),
    );
    _persistWorkbenchPreferences();
  }

  void _setHiddenRolesManual(Set<String> hiddenRoles) {
    _overlayController.setHiddenRolesManual(hiddenRoles);
    final mode = _displayPreferences.mode;
    final roles = <String, bool>{..._displayPreferences.active.roles};
    for (final role in [
      'point',
      ...technicalRoles.where(
        (role) => role != 'dimension' && role != 'annotation',
      ),
    ]) {
      roles[role] = !hiddenRoles.contains(role);
    }
    final current = _displayPreferences.active;
    _setModeDisplaySettings(
      mode,
      current.copyWith(
        roles: roles,
        showDimensions: !hiddenRoles.contains('dimension'),
        showAnnotations: !hiddenRoles.contains('annotation'),
      ),
    );
    _persistWorkbenchPreferences();
  }

  void _setPreviewMode(RenderMode mode) {
    final next = _displayPreferences.copyWith(mode: mode);
    setState(() => _displayPreferences = next);
    WorkbenchDisplayPreferencesStore.save(next);
  }

  void _setModeDisplaySettings(
    RenderMode mode,
    WorkbenchModeDisplaySettings settings,
  ) {
    final next = _displayPreferences.updateMode(mode, settings);
    setState(() => _displayPreferences = next);
    WorkbenchDisplayPreferencesStore.save(next);
  }

  void _showDisplaySettings() {
    showDialog<void>(
      context: context,
      builder: (context) => WorkbenchDisplaySettingsDialog(
        activeMode: _displayPreferences.mode,
        modes: _displayPreferences.modes,
        onChanged: _setModeDisplaySettings,
      ),
    );
  }

  String _themeInkHex(BuildContext context) {
    final theme = Theme.of(context);
    final color =
        theme.extension<RelGeoThemeExtension>()?.canvasTextColor ??
        theme.colorScheme.onSurface;
    final rgb = color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);
    return '#$rgb';
  }

  RenderRequest _workbenchPreviewRequest({required String themeInk}) {
    final settings = _displayPreferences.active;
    final isRenderedView = _displayPreferences.mode == RenderMode.renderedView;
    final roles = <String, bool>{};
    if (!isRenderedView) {
      for (final role in _overlayController.hiddenRoles) {
        if (role != 'dimension' && role != 'annotation') roles[role] = false;
      }
      roles.addAll(
        Map.fromEntries(
          settings.roles.entries.where(
            (entry) => entry.key != 'dimension' && entry.key != 'annotation',
          ),
        ),
      );
      roles['dimension'] = settings.showDimensions;
      roles['annotation'] = settings.showAnnotations;
    } else {
      roles.addAll(settings.roles);
    }
    final sheetId = _selectedSheetId;
    final target = sheetId == null
        ? const RenderTarget.scene()
        : RenderTarget.sheet(sheetId);
    final overlay = isRenderedView
        ? const OverlayOptions()
        : OverlayOptions(
            showAnchors: settings.showAnchors,
            showLabels: settings.showLabels,
            showBoundingBoxes: settings.showBoundingBoxes,
          );
    return RenderRequest(
      mode: _displayPreferences.mode,
      preview: PreviewConfig(
        mode: _displayPreferences.mode,
        target: target,
        screenSpace: settings.screenSpace,
        lineworkColor: themeInk,
        lineworkFillOpacity: settings.lineworkFillOpacity,
        renderedStyle: isRenderedView
            ? settings.resolvedRenderedStyle
            : const ExportStyle(),
        visibility: RenderVisibility(
          roles: roles,
          overlaysEnabled:
              overlay.showAnchors ||
              overlay.showLabels ||
              overlay.showBoundingBoxes,
          anchors: overlay.showAnchors,
          labels: overlay.showLabels,
          bounds: overlay.showBoundingBoxes,
        ),
      ),
    );
  }

  BoundingBox? get _displayBounds {
    if (_scene == null) return null;
    if (_selectedSheetId != null &&
        _scene!.sheets.containsKey(_selectedSheetId)) {
      final sheet = _scene!.sheets[_selectedSheetId]!;
      return BoundingBox(x: 0, y: 0, width: sheet.width, height: sheet.height);
    }
    return CanvasPainter.modelBounds(_scene!);
  }

  // Default starter DSL
  static const String _newDocumentDSL = '''# New RelGeo document
scene:
  unit: mm
objects: {}
''';

  static const String _defaultDSL = '''# RelGeo CAD Workbench v0.5
scene:
  unit: mm
  padding: 20

parameters:
  lebar: 120
  tinggi: 80
  lubang_r: 18

derived:
  cx: lebar / 2
  cy: tinggi / 2

objects:
  plat:
    type: rect
    size: [lebar, tinggi]
    meta:
      role: final
      fill: "#1e293b"
      stroke: "#00FFCC"

  c_lubang:
    type: circle
    center: [cx, cy]
    radius: lubang_r
    meta:
      role: centerline
      stroke: "#F43F5E"

  sub_lubang:
    type: boolean
    operation: subtract
    base: plat
    tools: [c_lubang]
    meta:
      role: final
      fill: "#1e293b"
      stroke: "#00FFCC"

  as_horizontal:
    type: line
    start: [-20, cy]
    end: [lebar + 20, cy]
    meta:
      role: centerline

  as_vertical:
    type: line
    start: [cx, -20]
    end: [cx, tinggi + 20]
    meta:
      role: centerline

  dim_lebar:
    type: dimension
    kind: linear
    from: plat.topLeft
    to: plat.topRight
    offset: -30
    text: "L = \${lebar} mm"
    meta:
      role: dimension

  dim_tinggi:
    type: dimension
    kind: linear
    from: plat.topLeft
    to: plat.bottomLeft
    offset: -35
    text: "H = \${tinggi} mm"
    meta:
      role: dimension
''';

  @override
  void initState() {
    super.initState();
    final initialDsl = widget.initialDsl ?? _defaultDSL;
    _documentSession = WorkbenchDocumentSession(initialSource: initialDsl);
    _documentSession.addListener(_onDocumentSessionChanged);
    _editorController = WorkbenchEditorController.fromText(initialDsl);
    _editorController.addListener(_onCodeChanged);
    _viewportController.addListener(() {
      _zoomLevel.value = _viewportController.zoomLevel;
    });
    _overlayController.addListener(() {
      if (mounted) setState(() {});
    });
    _documentController.addListener(() {
      if (mounted) setState(() {});
    });
    _layoutController.addListener(_onLayoutChanged);
    _selectionController.addListener(_onSelectionChanged);
    _applyBehaviorPreset(_workbenchProfile);
    _compileDSL(initialDsl);
    _loadWorkbenchPreferences();
    _loadLayoutPreferences();
    _loadRecentDocuments();
    _loadRecoveryDraft();
  }

  Future<void> _loadWorkbenchPreferences() async {
    final saved = await _preferencesController.load();
    final displayPreferences = await WorkbenchDisplayPreferencesStore.load();
    if (!mounted) return;
    setState(() => _displayPreferences = displayPreferences);
    if (saved == null) return;

    _overlayController.restore(
      overlay: OverlayOptions(
        showAnchors: saved.showAnchors,
        showLabels: saved.showLabels,
        showBoundingBoxes: saved.showBoundingBoxes,
      ),
      hiddenRoles: saved.hiddenRoles,
      followProfileOverlay: saved.followProfileOverlay,
      followProfileRoleFilter: saved.followProfileRoleFilter,
    );
  }

  Future<void> _loadLayoutPreferences() async {
    final saved = await _layoutPersistenceController.loadSnapshot();
    if (!mounted || saved == null) return;
    _layoutController.restore(saved.layout, dockedRoot: saved.dockedRoot);
  }

  Future<void> _loadRecentDocuments() async {
    final recent = await _recentDocumentsStore.load();
    if (!mounted) return;
    setState(() => _recentDocuments = recent);
  }

  Future<void> _loadRecoveryDraft() async {
    final draft = await _recoveryStore.load();
    if (!mounted || draft == null || draft.source == _documentSession.source) {
      return;
    }
    final restore = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recover unsaved document?'),
        content: Text(
          'An interrupted draft${draft.name == null ? '' : ' (${draft.name})'} '
          'is available.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('DISCARD'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('RESTORE'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (restore == true) {
      _documentSession.markLoaded(
        source: draft.source,
        path: draft.path,
        name: draft.name,
      );
      _editorController.replaceDocument(draft.source);
      await _recoveryStore.clear();
      _compileDSL(draft.source);
    } else {
      await _recoveryStore.clear();
    }
  }

  @override
  void didUpdateWidget(covariant CADWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workbenchProfileId != widget.workbenchProfileId) {
      if (_overlayController.followProfileOverlay ||
          _overlayController.followProfileRoleFilter) {
        _applyBehaviorPreset(
          _workbenchProfile,
          includeOverlay: _overlayController.followProfileOverlay,
          includeRoleFilter: _overlayController.followProfileRoleFilter,
        );
      }
      _persistWorkbenchPreferences();
    }
  }

  @override
  void dispose() {
    final mcpServer = _mcpServer;
    if (mcpServer != null) unawaited(mcpServer.stop());
    _documentSession.removeListener(_onDocumentSessionChanged);
    _documentSession.dispose();
    _selectionController.removeListener(_onSelectionChanged);
    _selectionController.dispose();
    _layoutController.removeListener(_onLayoutChanged);
    unawaited(_layoutPersistenceController.flush());
    _layoutPersistenceController.dispose();
    _layoutController.dispose();
    _editorController.dispose();
    _compileDebounce?.cancel();
    _zoomLevel.dispose();
    _viewportController.dispose();
    _overlayController.dispose();
    _documentController.dispose();
    super.dispose();
  }

  void _onLayoutChanged() {
    _layoutPersistenceController.scheduleSnapshot(
      WorkbenchLayoutSnapshot(
        layout: _layoutController.layout,
        dockedRoot: _layoutController.dockedRoot,
      ),
    );
    if (mounted) setState(() {});
  }

  void _onDocumentSessionChanged() {
    widget.onDocumentDirtyChanged?.call(_documentSession.isDirty);
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  Future<bool> _confirmDiscardChangesIfNeeded() async {
    if (!_documentSession.isDirty) return true;
    final confirm = widget.onConfirmDiscardChanges;
    if (confirm != null) return await confirm();
    if (!mounted) return false;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'The current document has unsaved changes. Discard them and continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  Future<void> _runLifecycleAction(VoidCallback? action) async {
    if (action == null || !await _confirmDiscardChangesIfNeeded()) return;
    action();
  }

  void _applyLayoutProfile(WorkbenchLayoutProfile profile) {
    _layoutController.applyProfile(profile);
  }

  void _onCodeChanged() {
    _documentSession.updateSource(_editorController.text);
    unawaited(
      _documentSession.isDirty
          ? _recoveryStore.save(
              WorkbenchRecoveryDraft(
                documentId: _documentSession.documentId,
                source: _editorController.text,
                path: _documentPath,
                name: _documentName,
              ),
            )
          : _recoveryStore.clear(),
    );
    _compileDebounce?.cancel();
    _compileDebounce = Timer(const Duration(milliseconds: 180), () {
      if (mounted) _compileDSL(_editorController.text);
    });
  }

  String? _setComponentEffectTarget(
    String componentId,
    String parameter,
    Object value,
  ) {
    try {
      final source = setComponentEffectTargetBinding(
        _editorController.text,
        componentId,
        parameter,
        value,
      );
      final document = loadYaml(source);
      if (document is! Map) return 'The document must be a YAML mapping.';
      resolveGeometry(
        document,
        ResolveOptions(
          mode: 'validate',
          overrides: _paramOverrides,
          targetUnit: _targetUnit,
        ),
      );
      _editorController.applyAgentSource(source);
      _compileDSL(source);
      return null;
    } catch (error) {
      return error.toString();
    }
  }

  void _compileDSL(String code) {
    _compileDebounce?.cancel();
    _compileDebounce = null;
    try {
      final doc = loadYaml(code);
      if (doc is! Map) {
        throw Exception('YAML format must represent a Map structure.');
      }

      final documentSettings = WorkbenchDocumentSettings.fromDocument(
        doc,
        existingParamOverrides: _paramOverrides,
        currentTargetUnit: _targetUnit,
      );
      _profiles = documentSettings.profiles;
      if (_activeProfile != null && !_profiles.containsKey(_activeProfile)) {
        _activeProfile = null;
      }
      _paramValues = documentSettings.paramValues;
      _paramOverrides = documentSettings.paramOverrides;
      _documentController.setParameters(
        values: documentSettings.paramValues,
        overrides: documentSettings.paramOverrides,
        specs: documentSettings.parameterSpecs,
      );
      _targetUnit = documentSettings.targetUnit;

      // ── Compile ──────────────────────────────────
      final scene = resolveGeometry(
        doc,
        ResolveOptions(overrides: _paramOverrides, targetUnit: _targetUnit),
      );

      setState(() {
        _yamlError = null;
        _compilerError = null;
        _yamlDiagnosticError = null;
        _compilerDiagnosticError = null;
        _scene = scene;
        if (_selectionController.selectedObjectId != null &&
            !scene.objects.containsKey(_selectionController.selectedObjectId)) {
          _selectionController.clear();
        }
        if (scene.sheets.isEmpty) {
          _selectedSheetId = null;
        } else if (_selectedSheetId == null ||
            !scene.sheets.containsKey(_selectedSheetId)) {
          _selectedSheetId = scene.sheets.keys.first;
        }
      });
    } on YamlException catch (e) {
      _yamlDiagnosticError = e;
      _compilerDiagnosticError = null;
      setState(() {
        _yamlError = e.message;
        _compilerError = null;
      });
    } catch (e) {
      _yamlDiagnosticError = null;
      _compilerDiagnosticError = e;
      setState(() {
        _yamlError = null;
        _compilerError = e.toString();
      });
    }
  }

  void _applyProfile(String? profileName) {
    final documentSettings = WorkbenchDocumentSettings(
      profiles: _profiles,
      paramValues: _paramValues,
      paramOverrides: _paramOverrides,
      targetUnit: _targetUnit,
    );
    setState(() {
      _activeProfile = profileName;
      _documentController.setParamOverrides(
        documentSettings.overridesForProfile(profileName),
      );
    });
    _compileDSL(_editorController.text);
  }

  // ─────────────────────────────────────────────
  // Viewport Controls
  // ─────────────────────────────────────────────

  void _resetViewport() {
    final bbox = _displayBounds;
    if (bbox == null) return;
    _viewportController.reset(
      bbox,
      fallbackViewportSize: _fallbackViewportSize,
    );
  }

  void _fitViewport() {
    final bbox = _displayBounds;
    if (bbox == null) return;
    if (bbox.width < 1 || bbox.height < 1) return;

    _viewportController.fit(bbox, fallbackViewportSize: _fallbackViewportSize);
  }

  void _zoomIn() {
    if (_scene == null) return;
    _viewportController.zoomIn(fallbackViewportSize: _fallbackViewportSize);
  }

  void _zoomOut() {
    if (_scene == null) return;
    _viewportController.zoomOut(fallbackViewportSize: _fallbackViewportSize);
  }

  void _selectObjectAt(Offset localPosition) {
    final scene = _scene;
    final bounds = _displayBounds;
    if (scene == null || bounds == null) return;
    final scenePosition = _viewportController.transformationController.toScene(
      localPosition,
    );
    final scale = _selectedSheetId == null
        ? CanvasPainter.modelScale(scene)
        : 1.0;
    final objectId = _selectionController.hitTest(scene, (
      x: (scenePosition.dx + bounds.x) / scale,
      y: (scenePosition.dy + bounds.y) / scale,
    ), hiddenRoles: _overlayController.hiddenRoles);
    _selectionController.select(objectId);
  }

  String get _activeSurfaceLabel => _selectedSheetId != null
      ? 'Sheet/View: ${_selectedSheetId!}'
      : 'Model Preview';

  String get _activePreviewRouteLabel => _selectedSheetId != null
      ? 'Sheet/view physical preview route'
      : 'Scene model preview route';

  // ─────────────────────────────────────────────
  // SVG Export
  // ─────────────────────────────────────────────

  Future<void> _exportModelSVG() => _exportSVGTarget(null);

  Future<void> _exportSheetSVG() {
    final sheetId = _selectedSheetId;
    if (sheetId == null) return Future<void>.value();
    return _exportSVGTarget(sheetId);
  }

  Future<void> _exportSVGTarget(String? sheetId) async {
    try {
      final scene = _scene;
      if (scene == null) throw Exception('Scene belum dikompilasi.');
      final svg = SvgExporter.generateSVG(
        scene,
        request: RenderRequest(
          export: ExportConfig(
            target: sheetId == null
                ? const RenderTarget.scene()
                : RenderTarget.sheet(sheetId),
            // RenderedView role settings are shared by its editor preview and
            // export. Work-mode roles and all editor overlays stay excluded.
            visibility: RenderVisibility(
              roles:
                  _displayPreferences.modes[RenderMode.renderedView]?.roles ??
                  const {'point': false},
            ),
            style:
                _displayPreferences
                    .modes[RenderMode.renderedView]
                    ?.resolvedRenderedStyle ??
                const ExportStyle(),
          ),
        ),
      );
      if (svg.isEmpty) throw Exception('Hasil kompilasi kosong.');

      final surfaceLabel = sheetId != null
          ? 'Sheet/View: $sheetId'
          : 'Model Preview';
      final dialogTitle = sheetId != null
          ? 'Simpan SVG Sheet/View'
          : 'Simpan SVG Model Preview';
      final fileName = sheetId != null
          ? 'relgeo-sheet-$sheetId.svg'
          : 'relgeo-model-preview.svg';

      final outputFile = await _svgExportController.saveSvg(
        dialogTitle: dialogTitle,
        fileName: fileName,
        svg: svg,
      );
      if (outputFile == null) return;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'SVG $surfaceLabel berhasil disimpan ke: $outputFile',
            ),
            action: SnackBarAction(
              label: 'LIHAT',
              onPressed: () => _showSVGDialog(svg, surfaceLabel: surfaceLabel),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFEF4444),
            content: Text('Gagal menyimpan SVG: $e'),
          ),
        );
      }
    }
  }

  void _showSVGDialog(String code, {String? surfaceLabel}) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('SVG EXPORT · ${surfaceLabel ?? _activeSurfaceLabel}'),
        content: SizedBox(
          width: 600,
          height: 400,
          child: SingleChildScrollView(
            child: SelectableText(
              code,
              style: TextStyle(
                fontFamily: 'Courier',
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('TUTUP'),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────
  // UI Build
  // ─────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final hasError = _yamlError != null || _compilerError != null;
    final commandRegistry = _buildCommandRegistry();
    final chromeProfile = _workbenchProfile.withChromeTheme(
      Theme.of(context).colorScheme,
    );

    final shell = WorkbenchCompositionShell(
      menuBar: WorkbenchPlatformMenuBar.usesNativeMenu
          ? (widget.showInWindowMenu != false
                ? WorkbenchMenuBar(registry: commandRegistry)
                : null)
          : WorkbenchMenuBar(registry: commandRegistry),
      navbar: _buildNavbar(hasError, commandRegistry),
      layoutController: _layoutController,
      editor: WorkbenchCommandContextMenu(
        registry: commandRegistry,
        commandIds: const [
          WorkbenchCommandId.undo,
          WorkbenchCommandId.redo,
          WorkbenchCommandId.copySource,
          WorkbenchCommandId.recompileDocument,
        ],
        child: WorkbenchEditorFeature(
          contract: WorkbenchEditorContract(
            controller: _editorController.editingController,
            visualProfile: chromeProfile,
          ),
          onClose: () => _layoutController.closePanel(WorkbenchPanelId.editor),
          onFloat: () => _layoutController.setPlacement(
            WorkbenchPanelId.editor,
            WorkbenchPanelPlacement.floating,
          ),
        ),
      ),
      parameters: _paramValues.isEmpty
          ? null
          : WorkbenchCommandContextMenu(
              registry: commandRegistry,
              commandIds: const [WorkbenchCommandId.resetDocumentParameters],
              child: WorkbenchParametersFeature(
                contract: WorkbenchParametersContract(
                  paramValues: _paramValues,
                  paramOverrides: _paramOverrides,
                  parameterSpecs: _documentController.parameterSpecs,
                  targetUnit: _targetUnit.name,
                  onParamChanged: (pName, value) {
                    _documentController.setParamOverride(pName, value);
                    _compileDSL(_editorController.text);
                  },
                  onParamReset: () {
                    _documentController.clearParamOverrides();
                    _compileDSL(_editorController.text);
                  },
                  visualProfile: chromeProfile,
                ),
                onClose: () =>
                    _layoutController.closePanel(WorkbenchPanelId.parameters),
                onFloat: () => _layoutController.setPlacement(
                  WorkbenchPanelId.parameters,
                  WorkbenchPanelPlacement.floating,
                ),
              ),
            ),
      viewport: _buildViewportPanel(commandRegistry),
      inspector: WorkbenchCommandContextMenu(
        registry: commandRegistry,
        commandIds: const [
          WorkbenchCommandId.copySource,
          WorkbenchCommandId.recompileDocument,
        ],
        child: WorkbenchInspectorFeature(
          contract: WorkbenchInspectorContract(
            scene: _scene,
            yamlError: _yamlError,
            compilerError: _compilerError,
            targetUnit: _targetUnit.name,
            visualProfile: chromeProfile,
            themeTokens: Theme.of(context).extension<RelGeoThemeExtension>(),
            selectedObjectId: _selectionController.selectedObjectId,
            onSelectObject: _selectionController.select,
            source: _editorController.text,
            onSetEffectTarget: _setComponentEffectTarget,
          ),
          onClose: () =>
              _layoutController.closePanel(WorkbenchPanelId.inspector),
          onFloat: () => _layoutController.setPlacement(
            WorkbenchPanelId.inspector,
            WorkbenchPanelPlacement.floating,
          ),
        ),
      ),
    );

    final commandSurface = WorkbenchCommandSurface(
      registry: commandRegistry,
      child: shell,
    );
    return WorkbenchPlatformMenuBar(
      registry: commandRegistry,
      child: commandSurface,
    );
  }

  WorkbenchCommandRegistry _buildCommandRegistry() {
    return WorkbenchCommandRegistry([
      WorkbenchCommand(
        id: WorkbenchCommandId.newDocument,
        menu: 'File',
        label: 'New document',
        enabled: widget.onNewDocument != null || widget.fileService != null,
        onInvoke: () {
          if (widget.onNewDocument != null) {
            unawaited(_runLifecycleAction(widget.onNewDocument));
          } else {
            unawaited(_createNewDocument());
          }
        },
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyN),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyN),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.openDocument,
        menu: 'File',
        label: 'Open document…',
        enabled: widget.onOpenDocument != null || widget.fileService != null,
        onInvoke: () {
          if (widget.onOpenDocument != null) {
            unawaited(_runLifecycleAction(widget.onOpenDocument));
          } else {
            unawaited(_openDocumentFromFileService());
          }
        },
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyO),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyO),
      ),
      if (_recentDocuments.isNotEmpty ||
          widget.fileService is WorkbenchRecentDocumentFileService)
        if (_recentDocuments.isEmpty)
          WorkbenchCommand(
            id: WorkbenchCommandId.openRecentDocument,
            menu: 'File',
            submenuPath: const ['Recent'],
            label: 'No recent documents',
            enabled: false,
            onInvoke: () {},
          )
        else
          for (final document in _recentDocuments)
            WorkbenchCommand(
              id: WorkbenchCommandId.openRecentDocument,
              menu: 'File',
              submenuPath: const ['Recent'],
              label: document.name,
              onInvoke: () => unawaited(_openRecentDocument(document.path)),
            ),
      WorkbenchCommand(
        id: WorkbenchCommandId.saveDocument,
        menu: 'File',
        label: 'Save document',
        enabled:
            widget.onSaveDocument != null ||
            widget.onSaveDocumentWithResult != null ||
            widget.fileService != null,
        onInvoke: () {
          if (widget.onSaveDocumentWithResult != null) {
            unawaited(_saveDocumentWithHostResult(saveAs: false));
          } else if (widget.onSaveDocument != null) {
            widget.onSaveDocument!.call();
          } else {
            unawaited(_saveDocumentToFileService(saveAs: false));
          }
        },
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyS),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyS),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.saveAsDocument,
        menu: 'File',
        label: 'Save document as…',
        enabled:
            widget.onSaveAsDocument != null ||
            widget.onSaveDocumentWithResult != null ||
            widget.fileService != null,
        onInvoke: () {
          if (widget.onSaveDocumentWithResult != null) {
            unawaited(_saveDocumentWithHostResult(saveAs: true));
          } else if (widget.onSaveAsDocument != null) {
            widget.onSaveAsDocument!.call();
          } else {
            unawaited(_saveDocumentToFileService(saveAs: true));
          }
        },
        shortcut: WorkbenchShortcut.primary(
          LogicalKeyboardKey.keyS,
          shift: true,
        ),
        shortcutActivator: WorkbenchShortcut.primary(
          LogicalKeyboardKey.keyS,
          shift: true,
        ),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.closeDocument,
        menu: 'File',
        label: 'Close document',
        enabled: widget.onCloseDocument != null || widget.fileService != null,
        onInvoke: () => unawaited(_closeDocument()),
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyW),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyW),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.quitApplication,
        menu: 'File',
        label: 'Quit RelGeo',
        enabled: widget.onQuitApplication != null,
        onInvoke: () =>
            unawaited(_runLifecycleAction(widget.onQuitApplication)),
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyQ),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyQ),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.exportSvgModel,
        menu: 'File',
        submenuPath: const ['Export', 'SVG'],
        label: 'Model',
        enabled: _scene != null,
        onInvoke: _exportModelSVG,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.exportSvgSheet,
        menu: 'File',
        submenuPath: const ['Export', 'SVG'],
        label: 'Sheet / View',
        enabled: _scene?.sheets.isNotEmpty == true && _selectedSheetId != null,
        onInvoke: _exportSheetSVG,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.undo,
        menu: 'Edit',
        label: 'Undo',
        enabled: _editorController.editingController.canUndo,
        onInvoke: _editorController.editingController.undo,
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyZ),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyZ),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.redo,
        menu: 'Edit',
        label: 'Redo',
        enabled: _editorController.editingController.canRedo,
        onInvoke: _editorController.editingController.redo,
        shortcut: WorkbenchShortcut.primary(
          LogicalKeyboardKey.keyZ,
          shift: true,
        ),
        shortcutActivator: WorkbenchShortcut.primary(
          LogicalKeyboardKey.keyZ,
          shift: true,
        ),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.copySource,
        menu: 'Edit',
        label: 'Copy source',
        onInvoke: _copySourceToClipboard,
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.keyC),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.keyC),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.recompileDocument,
        menu: 'Document',
        label: 'Recompile document',
        onInvoke: () => _compileDSL(_editorController.text),
        shortcut: const SingleActivator(LogicalKeyboardKey.f5),
        shortcutActivator: const SingleActivator(LogicalKeyboardKey.f5),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.resetDocumentParameters,
        menu: 'Document',
        label: 'Reset parameter overrides',
        enabled: _paramValues.isNotEmpty,
        onInvoke: _resetDocumentParameters,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.zoomIn,
        menu: 'View',
        label: 'Zoom in',
        onInvoke: _zoomIn,
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.add),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.add),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.zoomOut,
        menu: 'View',
        label: 'Zoom out',
        onInvoke: _zoomOut,
        shortcut: WorkbenchShortcut.primary(LogicalKeyboardKey.minus),
        shortcutActivator: WorkbenchShortcut.primary(LogicalKeyboardKey.minus),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.fitViewport,
        menu: 'View',
        label: 'Fit viewport',
        onInvoke: _fitViewport,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.resetViewport,
        menu: 'View',
        label: 'Reset viewport',
        onInvoke: _resetViewport,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.toggleEditorPanel,
        menu: 'View',
        submenuPath: const ['Panels'],
        label: 'Code editor',
        checked: _layoutController.isPanelVisible(WorkbenchPanelId.editor),
        onInvoke: () => _layoutController.togglePanel(WorkbenchPanelId.editor),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.togglePreviewPanel,
        menu: 'View',
        submenuPath: const ['Panels'],
        label: 'Preview',
        checked: _layoutController.isPanelVisible(WorkbenchPanelId.preview),
        onInvoke: () => _layoutController.togglePanel(WorkbenchPanelId.preview),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.toggleInspectorPanel,
        menu: 'View',
        submenuPath: const ['Panels'],
        label: 'Inspector',
        checked: _layoutController.isPanelVisible(WorkbenchPanelId.inspector),
        onInvoke: () =>
            _layoutController.togglePanel(WorkbenchPanelId.inspector),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.toggleParametersPanel,
        menu: 'View',
        submenuPath: const ['Panels'],
        label: 'Parameters',
        enabled: _paramValues.isNotEmpty,
        checked:
            _paramValues.isNotEmpty &&
            _layoutController.isPanelVisible(WorkbenchPanelId.parameters),
        onInvoke: () => _layoutController.togglePanel(
          WorkbenchPanelId.parameters,
          availability: _paramValues.isEmpty
              ? WorkbenchPanelAvailability.unavailable
              : WorkbenchPanelAvailability.available,
        ),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.toggleSceneGraph,
        menu: 'View',
        submenuPath: const ['Panels'],
        label: 'Dependency graph',
        checked: _showSceneGraph,
        enabled: _scene != null,
        onInvoke: () => setState(() => _showSceneGraph = !_showSceneGraph),
        shortcut: WorkbenchShortcut.primary(
          LogicalKeyboardKey.keyG,
          shift: true,
        ),
        shortcutActivator: WorkbenchShortcut.primary(
          LogicalKeyboardKey.keyG,
          shift: true,
        ),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.resetLayout,
        menu: 'View',
        label: 'Reset layout',
        onInvoke: _layoutController.reset,
      ),
      ..._buildPanelPlacementCommands(),
      for (final profile in WorkbenchLayoutProfiles.all)
        WorkbenchCommand(
          id: switch (profile.id) {
            'standard' => WorkbenchCommandId.standardLayoutProfile,
            'writing' => WorkbenchCommandId.writingLayoutProfile,
            'preview' => WorkbenchCommandId.previewLayoutProfile,
            'inspect' => WorkbenchCommandId.inspectLayoutProfile,
            _ => WorkbenchCommandId.minimalLayoutProfile,
          },
          menu: 'Workbench',
          label: profile.label,
          checked: _layoutController.layout.activeProfileId == profile.id,
          onInvoke: () => _applyLayoutProfile(profile),
        ),
      WorkbenchCommand(
        id: WorkbenchCommandId.lightTheme,
        menu: 'View',
        submenuPath: const ['Appearance'],
        label: 'Light',
        onInvoke: () =>
            widget.onThemePreferenceChanged?.call(RelGeoThemePreference.light),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.darkTheme,
        menu: 'View',
        submenuPath: const ['Appearance'],
        label: 'Dark',
        onInvoke: () =>
            widget.onThemePreferenceChanged?.call(RelGeoThemePreference.dark),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.followSystemTheme,
        menu: 'View',
        submenuPath: const ['Appearance'],
        label: 'Follow system appearance',
        enabled: widget.onResetThemePreference != null,
        onInvoke: () => widget.onResetThemePreference?.call(),
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.resetPreferences,
        menu: 'Workbench',
        label: 'Reset workbench preferences',
        onInvoke: _resetWorkbenchPreferences,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.mcpServer,
        menu: 'Workbench',
        label: 'MCP Server…',
        // A macOS native menu dispatches this callback over a platform
        // channel. Push the modal after that menu-selection event has
        // unwound so the dialog receives the next pointer/focus events.
        onInvoke: _scheduleMcpServerDialog,
      ),
      WorkbenchCommand(
        id: WorkbenchCommandId.aboutRelGeo,
        menu: 'Help',
        label: 'About RelGeo',
        onInvoke: _showAboutDialog,
      ),
    ]);
  }

  void _scheduleMcpServerDialog() {
    Timer.run(() {
      if (mounted) unawaited(_showMcpServerDialog());
    });
  }

  Future<void> _showMcpServerDialog() async {
    var busy = false;
    var allowDocumentEdits = false;
    var showToken = false;
    String? error;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final server = _mcpServer;
          final isRunning = server != null;
          final config = server == null
              ? null
              : const JsonEncoder.withIndent('  ').convert(<String, Object>{
                  'url': server.endpoint,
                  'headers': <String, String>{
                    'Authorization': 'Bearer ${server.token}',
                  },
                });
          return AlertDialog(
            title: const Text('RelGeo MCP Server'),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isRunning
                        ? server.permission == McpPermission.readWrite
                              ? 'Running locally with active-document edits enabled. Changes are undoable and are not saved automatically.'
                              : 'Running locally in read-only mode. MCP clients can search the bundled spec and inspect the active document.'
                        : 'Start a temporary local endpoint to let an MCP client search the bundled spec and inspect the active document.',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${isRunning && server.permission == McpPermission.readWrite || !isRunning && allowDocumentEdits ? 'Read and active-document edits' : 'Read-only'} · 127.0.0.1 · Stops with this workbench',
                  ),
                  if (!isRunning) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: allowDocumentEdits,
                      onChanged: busy
                          ? null
                          : (value) => setDialogState(
                              () => allowDocumentEdits = value ?? false,
                            ),
                      title: const Text(
                        'Allow MCP to edit the active document',
                      ),
                      subtitle: const Text(
                        'Edits are bounded, undoable, and never saved automatically.',
                      ),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                  ],
                  if (server != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Status: ${server.status.running ? 'running' : 'stopped'} · active requests: ${server.status.activeRequests}',
                    ),
                    const SizedBox(height: 10),
                    const Text('Endpoint'),
                    SelectableText(server.endpoint),
                    const SizedBox(height: 10),
                    const Text(
                      'Temporary bearer token (expires after 8 hours)',
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: SelectableText(
                            showToken
                                ? server.token
                                : 'Token hidden; use Copy endpoint and token to configure a client.',
                          ),
                        ),
                        IconButton(
                          tooltip: showToken ? 'Hide token' : 'Show token',
                          onPressed: () =>
                              setDialogState(() => showToken = !showToken),
                          icon: Icon(
                            showToken ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: config!)),
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy endpoint and token'),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
              if (isRunning)
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setDialogState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            await _stopMcpServer();
                          } catch (exception) {
                            error = exception.toString();
                          }
                          if (context.mounted) {
                            setDialogState(() => busy = false);
                          }
                        },
                  child: const Text('Stop server'),
                )
              else
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setDialogState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            await _startMcpServer(
                              allowDocumentEdits: allowDocumentEdits,
                            );
                          } catch (exception) {
                            error = exception.toString();
                          }
                          if (context.mounted) {
                            setDialogState(() => busy = false);
                          }
                        },
                  child: Text(busy ? 'Starting…' : 'Enable MCP'),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _startMcpServer({required bool allowDocumentEdits}) async {
    if (_mcpServer != null) return;
    final bridge = WorkbenchAgentBridge(
      session: _documentSession,
      editor: _editorController,
      diagnostics: () => WorkbenchImportDiagnostics.fromErrors(
        yamlError: _yamlError,
        yamlException: _yamlDiagnosticError,
        compilerError: _compilerError,
        compilerException: _compilerDiagnosticError,
        fileError: _documentFileError,
        sourceRevision: _documentSession.revision.toString(),
      ),
    );
    final server = await RelGeoMcpDesktopServer.start(
      bridge: bridge,
      permission: allowDocumentEdits
          ? McpPermission.readWrite
          : McpPermission.readOnly,
    );
    if (!mounted) {
      await server.stop();
      return;
    }
    setState(() => _mcpServer = server);
  }

  Future<void> _stopMcpServer() async {
    final server = _mcpServer;
    if (server == null) return;
    await server.stop();
    if (mounted) setState(() => _mcpServer = null);
  }

  List<WorkbenchCommand> _buildPanelPlacementCommands() {
    WorkbenchCommand placementCommand({
      required WorkbenchCommandId id,
      required WorkbenchPanelId panel,
      required WorkbenchPanelPlacement placement,
      required String label,
      bool enabled = true,
    }) {
      return WorkbenchCommand(
        id: id,
        menu: 'Workbench',
        label: label,
        enabled: enabled,
        onInvoke: () => _layoutController.setPlacement(panel, placement),
      );
    }

    final parametersAvailable = _paramValues.isNotEmpty;
    return [
      placementCommand(
        id: WorkbenchCommandId.dockEditorLeft,
        panel: WorkbenchPanelId.editor,
        placement: WorkbenchPanelPlacement.left,
        label: 'Dock Code editor left',
      ),
      placementCommand(
        id: WorkbenchCommandId.dockPreviewCenter,
        panel: WorkbenchPanelId.preview,
        placement: WorkbenchPanelPlacement.center,
        label: 'Dock Preview center',
      ),
      placementCommand(
        id: WorkbenchCommandId.dockInspectorRight,
        panel: WorkbenchPanelId.inspector,
        placement: WorkbenchPanelPlacement.right,
        label: 'Dock Inspector right',
      ),
      placementCommand(
        id: WorkbenchCommandId.dockParametersBottom,
        panel: WorkbenchPanelId.parameters,
        placement: WorkbenchPanelPlacement.bottom,
        label: 'Dock Parameters bottom',
        enabled: parametersAvailable,
      ),
      placementCommand(
        id: WorkbenchCommandId.floatEditor,
        panel: WorkbenchPanelId.editor,
        placement: WorkbenchPanelPlacement.floating,
        label: 'Float Code editor',
      ),
      placementCommand(
        id: WorkbenchCommandId.floatPreview,
        panel: WorkbenchPanelId.preview,
        placement: WorkbenchPanelPlacement.floating,
        label: 'Float Preview',
      ),
      placementCommand(
        id: WorkbenchCommandId.floatInspector,
        panel: WorkbenchPanelId.inspector,
        placement: WorkbenchPanelPlacement.floating,
        label: 'Float Inspector',
      ),
      placementCommand(
        id: WorkbenchCommandId.floatParameters,
        panel: WorkbenchPanelId.parameters,
        placement: WorkbenchPanelPlacement.floating,
        label: 'Float Parameters',
        enabled: parametersAvailable,
      ),
    ];
  }

  // ── Navbar ─────────────────────────────────────

  Widget _buildNavbar(bool hasError, WorkbenchCommandRegistry commandRegistry) {
    return AnimatedBuilder(
      animation: _documentSession,
      builder: (context, _) => WorkbenchNavbar(
        hasError: hasError,
        documentName: _documentName ?? 'Untitled',
        documentPath: _documentPath,
        documentDirty: _documentSession.isDirty,
        toolbar: ValueListenableBuilder<double>(
          valueListenable: _zoomLevel,
          builder: (context, zoomLevel, _) => _buildViewportToolbar(
            commandRegistry,
            zoomLevel: zoomLevel,
            showPreviewTools:
                _layoutController.panel(WorkbenchPanelId.preview).visibility ==
                WorkbenchPanelVisibility.visible,
          ),
        ),
      ),
    );
  }

  // ── Viewport Panel (tengah) ─────────────────

  Widget _buildViewportPanel(WorkbenchCommandRegistry commandRegistry) {
    return AnimatedBuilder(
      animation: _viewportController.transformationController,
      builder: (context, _) => WorkbenchCommandContextMenu(
        registry: commandRegistry,
        child: WorkbenchPreviewFeature(
          overlayToolbar: _buildOverlayToolbar(
            _workbenchProfile.withChromeTheme(Theme.of(context).colorScheme),
          ),
          panel: WorkbenchViewportPanel(
            visualProfile: _workbenchProfile.withChromeTheme(
              Theme.of(context).colorScheme,
            ),
            viewportController: _viewportController.transformationController,
            scene: _scene,
            displayBounds: _displayBounds,
            overlay: _displayPreferences.mode == RenderMode.renderedView
                ? const OverlayOptions()
                : _overlayController.overlay,
            zoomLevel: _zoomLevel.value,
            selectedSheetId: _selectedSheetId,
            hiddenRoles: _overlayController.hiddenRoles,
            onViewportSizeChanged: (size) {
              _viewportController.setViewportSize(size);
            },
            activeSheetPhysicalTargetLabel: _activeSheet != null
                ? _activeSheetPhysicalTargetLabel
                : null,
            activeSheetViewSummaryLabel: _activeSheet != null
                ? _activeSheetViewSummaryLabel
                : null,
            selectedObjectId: _selectionController.selectedObjectId,
            onCanvasTap: _selectObjectAt,
            showGraph: _showSceneGraph,
            showGrid:
                _displayPreferences.mode != RenderMode.renderedView &&
                _displayPreferences.active.showGrid,
            renderRequest: _workbenchPreviewRequest(
              themeInk: _themeInkHex(context),
            ),
            onToggleGraph: () =>
                setState(() => _showSceneGraph = !_showSceneGraph),
            onSelectObject: _selectionController.select,
          ),
          visualProfile: _workbenchProfile.withChromeTheme(
            Theme.of(context).colorScheme,
          ),
          onClose: () => _layoutController.closePanel(WorkbenchPanelId.preview),
          onFloat: () => _layoutController.setPlacement(
            WorkbenchPanelId.preview,
            WorkbenchPanelPlacement.floating,
          ),
        ),
      ),
    );
  }

  Widget _buildViewportToolbar(
    WorkbenchCommandRegistry commandRegistry, {
    double? zoomLevel,
    required bool showPreviewTools,
  }) {
    return WorkbenchViewportToolbar(
      visualProfile: _workbenchProfile,
      commandRegistry: commandRegistry,
      zoomLevel: zoomLevel ?? _viewportController.zoomLevel,
      targetUnitLabel: _targetUnit.name.toUpperCase(),
      previewRouteLabel: _activePreviewRouteLabel,
      workbenchProfileId: widget.workbenchProfileId,
      themePreference: widget.themePreference,
      showPreviewTools: showPreviewTools,
      onWorkbenchProfileChanged: widget.onWorkbenchProfileChanged,
      onThemePreferenceChanged: widget.onThemePreferenceChanged,
      documentProfileNames: _profiles.keys.toList(),
      activeProfile: _activeProfile,
      onProfileChanged: _applyProfile,
      previewTargets: [
        const WorkbenchPreviewTarget.model(),
        ...?_scene?.sheets.keys.map(WorkbenchPreviewTarget.sheet),
      ],
      selectedPreviewTarget: _documentController.previewTarget,
      previewMode: _displayPreferences.mode,
      onPreviewModeChanged: _setPreviewMode,
      onDisplaySettings: _showDisplaySettings,
      onPreviewTargetChanged: (value) {
        setState(() {
          _documentController.setPreviewTarget(value);
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fitViewport();
        });
      },
      onZoomIn: _zoomIn,
      onZoomOut: _zoomOut,
      onFitViewport: _fitViewport,
      onResetViewport: _resetViewport,
    );
  }

  Widget _buildOverlayToolbar(WorkbenchVisualProfile chromeProfile) {
    if (_displayPreferences.mode == RenderMode.renderedView) {
      return const SizedBox.shrink();
    }
    return WorkbenchOverlayToolbar(
      visualProfile: chromeProfile,
      overlay: OverlayOptions(
        showAnchors: _displayPreferences.active.showAnchors,
        showLabels: _displayPreferences.active.showLabels,
        showBoundingBoxes: _displayPreferences.active.showBoundingBoxes,
      ),
      hiddenRoles: {
        ..._displayPreferences.active.roles.entries
            .where((entry) => !entry.value)
            .map((entry) => entry.key),
        if (!_displayPreferences.active.showDimensions) 'dimension',
        if (!_displayPreferences.active.showAnnotations) 'annotation',
      },
      followProfileOverlay: _overlayController.followProfileOverlay,
      followProfileRoleFilter: _overlayController.followProfileRoleFilter,
      onFollowProfileOverlayChanged: _setFollowProfileOverlay,
      onFollowProfileRoleFilterChanged: _setFollowProfileRoleFilter,
      onOverlayChanged: _setOverlayManual,
      onHiddenRolesChanged: _setHiddenRolesManual,
    );
  }
}
