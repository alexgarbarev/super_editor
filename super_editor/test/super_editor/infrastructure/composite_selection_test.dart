import 'dart:ui' show TextAffinity;

import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';

/// Unit tests for the fork's composite-aware selection API: path-based
/// affinity, selection expansion over [AdjustedDocumentSelection], the
/// composite adjustment refinement ([Document.refineSelectionWithCompositeNodeAdjustments]),
/// and the isolation guard ([Document.shouldIsolateNodes]).
void main() {
  group('getAffinityBetweenPaths', () {
    test('orders composite children by their index', () {
      final document = _compositeDoc();

      expect(
        document.getAffinityBetweenPaths(
          NodePath(['table', 'cell-1']),
          NodePath(['table', 'cell-2']),
        ),
        TextAffinity.downstream,
      );
      expect(
        document.getAffinityBetweenPaths(
          NodePath(['table', 'cell-2']),
          NodePath(['table', 'cell-1']),
        ),
        TextAffinity.upstream,
      );
    });

    test('orders root-level nodes by their document index', () {
      final document = _compositeDoc();

      expect(
        document.getAffinityBetweenPaths(
          NodePath.withNodeId('first'),
          NodePath.withNodeId('last'),
        ),
        TextAffinity.downstream,
      );
      expect(
        document.getAffinityBetweenPaths(
          NodePath.withNodeId('last'),
          NodePath.withNodeId('first'),
        ),
        TextAffinity.upstream,
      );
    });

    test('orders a composite child against a root node by the top-level ancestor', () {
      final document = _compositeDoc();

      // 'table' (index 1) comes before 'last' (index 2).
      expect(
        document.getAffinityBetweenPaths(
          NodePath(['table', 'cell-1']),
          NodePath.withNodeId('last'),
        ),
        TextAffinity.downstream,
      );
      expect(
        document.getAffinityBetweenPaths(
          NodePath.withNodeId('last'),
          NodePath(['table', 'cell-2']),
        ),
        TextAffinity.upstream,
      );
    });
  });

  group('expandSelection', () {
    test('replaces the extent of a plain selection', () {
      final document = _compositeDoc();
      final selection = DocumentSelection(
        base: DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 0)),
        extent: DocumentPosition(nodeId: 'last', nodePosition: const TextNodePosition(offset: 0)),
      );

      final expanded = document.expandSelection(
        selection,
        DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 5)),
      );

      expect(
        expanded.base,
        DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 0)),
      );
      expect(
        expanded.extent,
        DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 5)),
      );
    });

    test('unwraps an AdjustedDocumentSelection back to its original base', () {
      final document = _compositeDoc();

      final originalBase =
          DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 0));
      final original = DocumentSelection(
        base: originalBase,
        extent: DocumentPosition(nodeId: 'last', nodePosition: const TextNodePosition(offset: 0)),
      );
      final adjusted = AdjustedDocumentSelection(
        base: DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 2)),
        extent: DocumentPosition(nodeId: 'last', nodePosition: const TextNodePosition(offset: 4)),
        original: original,
      );

      final expanded = document.expandSelection(
        adjusted,
        DocumentPosition(nodeId: 'cell-1', nodePosition: const TextNodePosition(offset: 1)),
      );

      // The base comes from the ORIGINAL selection, not the adjusted one.
      expect(expanded.base, originalBase);
      expect(
        expanded.extent,
        DocumentPosition(nodeId: 'cell-1', nodePosition: const TextNodePosition(offset: 1)),
      );
      // The expansion drops the adjustment wrapper.
      expect(expanded, isNot(isA<AdjustedDocumentSelection>()));
    });
  });

  group('refineSelectionWithCompositeNodeAdjustments', () {
    test('throws when the anchors are composite positions', () {
      final document = _compositeDoc();

      final selection = DocumentSelection(
        base: DocumentPosition(
          nodeId: 'table',
          nodePosition: CompositeNodePosition('cell-1', const TextNodePosition(offset: 0)),
        ),
        extent: DocumentPosition(nodeId: 'last', nodePosition: const TextNodePosition(offset: 0)),
      );

      expect(
        () => document.refineSelectionWithCompositeNodeAdjustments(selection),
        throwsA(isA<Exception>()),
      );
    });

    test('returns root-level selections unchanged', () {
      final document = _compositeDoc();

      final selection = DocumentSelection(
        base: DocumentPosition(nodeId: 'first', nodePosition: const TextNodePosition(offset: 0)),
        extent: DocumentPosition(nodeId: 'last', nodePosition: const TextNodePosition(offset: 4)),
      );

      expect(document.refineSelectionWithCompositeNodeAdjustments(selection), same(selection));
    });

    test('returns selections inside a non-adjusting composite unchanged', () {
      final document = _compositeDoc();

      final selection = DocumentSelection(
        base: DocumentPosition(nodeId: 'cell-1', nodePosition: const TextNodePosition(offset: 0)),
        extent: DocumentPosition(nodeId: 'cell-2', nodePosition: const TextNodePosition(offset: 5)),
      );

      // The default composite hooks return null -> nothing adjusted.
      expect(document.refineSelectionWithCompositeNodeAdjustments(selection), same(selection));
    });

    test('applies a composite adjustment and keeps the original selection', () {
      final document = _hookedDoc();

      final selection = DocumentSelection(
        base: DocumentPosition(nodeId: 'p1', nodePosition: const TextNodePosition(offset: 0)),
        extent: DocumentPosition(nodeId: 'p2', nodePosition: const TextNodePosition(offset: 5)),
      );

      final refined = document.refineSelectionWithCompositeNodeAdjustments(selection);

      expect(refined, isA<AdjustedDocumentSelection>());
      final adjusted = refined as AdjustedDocumentSelection;
      // The upstream anchor was moved by the composite's hook (offset 0 -> 2)...
      expect(
        adjusted.base,
        DocumentPosition(nodeId: 'p1', nodePosition: const TextNodePosition(offset: 2)),
      );
      // ...the downstream anchor is untouched...
      expect(
        adjusted.extent,
        DocumentPosition(nodeId: 'p2', nodePosition: const TextNodePosition(offset: 5)),
      );
      // ...and the original selection is preserved for shift-click behavior.
      expect(adjusted.original, same(selection));
    });
  });

  group('shouldIsolateNodes', () {
    test('does not isolate plain root-level nodes', () {
      final document = _compositeDoc();

      expect(document.shouldIsolateNodes(['first', 'last']), isFalse);
      expect(document.shouldIsolateNodes(['first']), isFalse);
    });

    test('isolates nodes across different isolating parents', () {
      final document = MutableDocument(nodes: [
        _IsolatingComposite(id: 'iso-a', childrenList: [
          ParagraphNode(id: 'a1', text: AttributedText('A1')),
        ]),
        _IsolatingComposite(id: 'iso-b', childrenList: [
          ParagraphNode(id: 'b1', text: AttributedText('B1')),
        ]),
      ]);

      expect(document.shouldIsolateNodes(['a1', 'b1']), isTrue);
    });

    test('does not isolate siblings within the same isolating parent', () {
      final document = MutableDocument(nodes: [
        _IsolatingComposite(id: 'iso', childrenList: [
          ParagraphNode(id: 'a1', text: AttributedText('A1')),
          ParagraphNode(id: 'a2', text: AttributedText('A2')),
        ]),
      ]);

      expect(document.shouldIsolateNodes(['a1', 'a2']), isFalse);
    });

    test('isolates a root node paired with a child of an isolating composite', () {
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'root-p', text: AttributedText('Root')),
        _IsolatingComposite(id: 'iso', childrenList: [
          ParagraphNode(id: 'a1', text: AttributedText('A1')),
        ]),
      ]);

      expect(document.shouldIsolateNodes(['root-p', 'a1']), isTrue);
    });

    test('does not isolate nodes across different non-isolating composites', () {
      final document = _compositeDoc();

      // 'cell-1' and 'last' live in different parents, but 'table' isn't isolating.
      expect(document.shouldIsolateNodes(['cell-1', 'last']), isFalse);
    });
  });

  group('AdjustedDocumentSelection', () {
    test('carries the adjusted positions and the original selection', () {
      final original = DocumentSelection(
        base: DocumentPosition(nodeId: 'a', nodePosition: const TextNodePosition(offset: 0)),
        extent: DocumentPosition(nodeId: 'b', nodePosition: const TextNodePosition(offset: 0)),
      );
      final adjusted = AdjustedDocumentSelection(
        base: DocumentPosition(nodeId: 'a', nodePosition: const TextNodePosition(offset: 1)),
        extent: DocumentPosition(nodeId: 'b', nodePosition: const TextNodePosition(offset: 2)),
        original: original,
      );

      expect(adjusted.base.nodePosition, const TextNodePosition(offset: 1));
      expect(adjusted.extent.nodePosition, const TextNodePosition(offset: 2));
      expect(adjusted.original, same(original));
    });
  });

  group('DocumentNodeLookupDirection', () {
    test('exposes the four directions', () {
      expect(
        DocumentNodeLookupDirection.values,
        containsAll(<DocumentNodeLookupDirection>[
          DocumentNodeLookupDirection.up,
          DocumentNodeLookupDirection.down,
          DocumentNodeLookupDirection.left,
          DocumentNodeLookupDirection.right,
        ]),
      );
    });
  });
}

/// `first` paragraph, `table` composite (cell-1, cell-2), `last` paragraph.
MutableDocument _compositeDoc() {
  return MutableDocument(nodes: [
    ParagraphNode(id: 'first', text: AttributedText('First')),
    _PlainComposite(id: 'table', childrenList: [
      ParagraphNode(id: 'cell-1', text: AttributedText('Cell 1')),
      ParagraphNode(id: 'cell-2', text: AttributedText('Cell 2')),
    ]),
    ParagraphNode(id: 'last', text: AttributedText('Last')),
  ]);
}

/// A single composite whose upstream anchor adjustments move the position to
/// offset 2 within its child.
MutableDocument _hookedDoc() {
  return MutableDocument(nodes: [
    _HookedComposite(id: 'hooked', childrenList: [
      ParagraphNode(id: 'p1', text: AttributedText('Hello')),
      ParagraphNode(id: 'p2', text: AttributedText('World')),
    ]),
  ]);
}

/// A composite with default behavior (no adjustments, not isolating).
class _PlainComposite extends CompositeNode {
  _PlainComposite({required super.id, required this.childrenList, super.metadata});

  @override
  final List<DocumentNode> childrenList;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _PlainComposite(id: id, childrenList: childrenList, metadata: {...metadata, ...newProperties});
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _PlainComposite(id: id, childrenList: childrenList, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _PlainComposite(id: id, childrenList: children, metadata: metadata);
  }
}

/// A composite that isolates its content and adjusts the upstream selection
/// anchor to offset 2 within its child.
class _HookedComposite extends _PlainComposite {
  _HookedComposite({required super.id, required super.childrenList, super.metadata});

  @override
  bool get isIsolating => true;

  @override
  CompositeNodePosition? adjustUpstreamPosition({
    required CompositeNodePosition upstreamPosition,
    CompositeNodePosition? downstreamPosition,
  }) {
    return upstreamPosition.moveWithinChild(const TextNodePosition(offset: 2));
  }

  @override
  _HookedComposite copyWithChildren(List<DocumentNode> children) {
    return _HookedComposite(id: id, childrenList: children, metadata: metadata);
  }
}

/// An isolating composite for the shouldIsolateNodes tests.
class _IsolatingComposite extends _PlainComposite {
  _IsolatingComposite({required super.id, required super.childrenList, super.metadata});

  @override
  bool get isIsolating => true;

  @override
  _IsolatingComposite copyWithChildren(List<DocumentNode> children) {
    return _IsolatingComposite(id: id, childrenList: children, metadata: metadata);
  }
}
