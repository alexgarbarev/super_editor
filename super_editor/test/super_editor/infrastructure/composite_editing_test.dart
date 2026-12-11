import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';
// postProcessCompositeNodesAfterDeletion is package-internal (not exported
// from super_editor.dart) — the tests live inside the package, so the src
// import is acceptable here.
import 'package:super_editor/src/core/document_composite_nodes.dart';

/// Unit tests for the fork's composite-aware editing operations: the
/// post-deletion normalization wave, content extraction across composites,
/// the paragraph-combining guard, and the parent-aware style selector.
void main() {
  group('postProcessCompositeNodesAfterDeletion', () {
    test('keeps parents whose children are merely reported changed', () {
      final cell = _ResolveCaptureNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello')),
      ]);
      final table = _ResolveCaptureNode(id: 'table', childrenList: [cell]);
      final document = MutableDocument(nodes: [table]);

      final changes = postProcess(
        document: document,
        events: [DocumentEdit(NodeChangeEvent('cell'))],
      );

      // The default resolution keeps the non-empty parent -> no new events.
      expect(changes, isEmpty);
      expect(document.getNodeById('table'), isNotNull);
    });

    test('removes a parent when the resolution returns null', () {
      final cell = _ResolveCaptureNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello')),
      ]);
      final table = _ResolveCaptureNode(
        id: 'table',
        childrenList: [cell],
        onResolve: (removed, emptied, flowed) => null, // Remove the table.
      );
      final document = MutableDocument(nodes: [table]);

      final changes = postProcess(
        document: document,
        events: [DocumentEdit(NodeChangeEvent('cell'))],
      );

      expect(document.getNodeById('table'), isNull);
      final removedEvents = changes
          .whereType<DocumentEdit>()
          .map((e) => e.change)
          .whereType<NodeRemovedEvent>()
          .toList();
      expect(removedEvents.length, 1);
      expect(removedEvents.single.nodeId, 'table');
    });

    test('replaces a parent when the resolution returns a new version', () {
      final cell = _ResolveCaptureNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello')),
      ]);
      late _ResolveCaptureNode table;
      table = _ResolveCaptureNode(
        id: 'table',
        childrenList: [cell],
        onResolve: (removed, emptied, flowed) => table.copyWithChildren(const []),
      );
      final document = MutableDocument(nodes: [table]);

      final changes = postProcess(
        document: document,
        events: [DocumentEdit(NodeChangeEvent('cell'))],
      );

      final replacedTable = document.getNodeById('table') as _ResolveCaptureNode;
      expect(replacedTable.children, isEmpty);
      final changeEvents = changes
          .whereType<DocumentEdit>()
          .map((e) => e.change)
          .whereType<NodeChangeEvent>()
          .toList();
      expect(changeEvents.length, 1);
      expect(changeEvents.single.nodeId, 'table');
    });

    test('passes removed child ids to the resolution', () {
      List<String>? removed;
      final cell = _ResolveCaptureNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello')),
      ]);
      late _ResolveCaptureNode table;
      table = _ResolveCaptureNode(
        id: 'table',
        childrenList: [cell],
        onResolve: (removedIds, emptied, flowed) {
          removed = removedIds;
          return table; // Keep.
        },
      );
      final document = MutableDocument(nodes: [table]);

      postProcess(
        document: document,
        events: [
          DocumentEdit(NodeRemovedEvent('cell', cell, parentNodeId: 'table')),
        ],
      );

      expect(removed, ['cell']);
      expect(document.getNodeById('table'), isNotNull);
    });

    test('reports selectionFlowedThrough from the selection paths', () {
      bool? flowed;
      final cell = _ResolveCaptureNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello')),
      ]);
      late _ResolveCaptureNode table;
      table = _ResolveCaptureNode(
        id: 'table',
        childrenList: [cell],
        onResolve: (removed, emptied, selectionFlowedThrough) {
          flowed = selectionFlowedThrough;
          return table;
        },
      );
      final document = MutableDocument(nodes: [table]);

      // A selection that started and ended OUTSIDE the table flowed through it.
      postProcess(
        document: document,
        events: [DocumentEdit(NodeChangeEvent('cell'))],
        startPath: NodePath(['elsewhere']),
        endPath: NodePath(['other']),
      );
      expect(flowed, isTrue);

      // A selection INSIDE the table did not flow through it.
      postProcess(
        document: document,
        events: [DocumentEdit(NodeChangeEvent('cell'))],
        startPath: NodePath(['table']),
        endPath: NodePath(['table', 'cell']),
      );
      expect(flowed, isFalse);
    });

    test('normalizes the whole chain bottom-up until no changes remain', () {
      // outer > table > cell > p1. The cell becoming empty replaces the table
      // with an empty version; the empty table then triggers the outer
      // composite's resolution, which removes it.
      final p1 = ParagraphNode(id: 'p1', text: AttributedText('Hello'));
      final cell = _ResolveCaptureNode(id: 'cell', childrenList: [p1]);
      late _ResolveCaptureNode table;
      table = _ResolveCaptureNode(
        id: 'table',
        childrenList: [cell],
        onResolve: (removed, emptied, flowed) => table.copyWithChildren(const []),
      );
      late _ResolveCaptureNode outer;
      outer = _ResolveCaptureNode(
        id: 'outer',
        childrenList: [table],
        onResolve: (removed, emptied, flowed) =>
            emptied.contains('table') ? null : outer, // Remove the outer.
      );
      final document = MutableDocument(nodes: [outer]);

      final changes = postProcess(
        document: document,
        events: [DocumentEdit(NodeChangeEvent('cell'))],
      );

      // The wave removed the whole chain.
      expect(document.getNodeById('outer'), isNull);
      expect(document.getNodeById('table'), isNull);
      expect(document.getNodeById('cell'), isNull);

      final eventIds = changes.whereType<DocumentEdit>().map((e) => e.change).map((c) {
        if (c is NodeChangeEvent) {
          return c.nodeId;
        }
        if (c is NodeRemovedEvent) {
          return c.nodeId;
        }
        return c.toString();
      }).toList();
      expect(eventIds, ['table', 'outer']);
    });
  });

  group('extractTextFromSelection', () {
    test('extracts text within a paragraph', () {
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello world')),
      ]);

      final text = extractTextFromSelection(
        document: document,
        documentSelection: DocumentSelection(
          base: DocumentPosition(nodeId: 'p1', nodePosition: const TextNodePosition(offset: 0)),
          extent: DocumentPosition(nodeId: 'p1', nodePosition: const TextNodePosition(offset: 5)),
        ),
      );

      expect(text, 'Hello');
    });

    test('extracts a partial selection inside a composite child', () {
      final document = MutableDocument(nodes: [
        _ResolveCaptureNode(id: 'table', childrenList: [
          ParagraphNode(id: 'c1', text: AttributedText('Hello')),
          ParagraphNode(id: 'c2', text: AttributedText('World')),
        ]),
      ]);

      final text = extractTextFromSelection(
        document: document,
        documentSelection: DocumentSelection(
          base: DocumentPosition(nodeId: 'c1', nodePosition: const TextNodePosition(offset: 1)),
          extent: DocumentPosition(nodeId: 'c1', nodePosition: const TextNodePosition(offset: 3)),
        ),
      );

      expect(text, 'el');
    });

    test('extracts text across composite children', () {
      final document = MutableDocument(nodes: [
        _ResolveCaptureNode(id: 'table', childrenList: [
          ParagraphNode(id: 'c1', text: AttributedText('Hello')),
          ParagraphNode(id: 'c2', text: AttributedText('World')),
        ]),
      ]);

      final text = extractTextFromSelection(
        document: document,
        documentSelection: DocumentSelection(
          base: DocumentPosition(nodeId: 'c1', nodePosition: const TextNodePosition(offset: 0)),
          extent: DocumentPosition(nodeId: 'c2', nodePosition: const TextNodePosition(offset: 5)),
        ),
      );

      expect(text, contains('Hello'));
      expect(text, contains('World'));
    });
  });

  group('CombineParagraphsCommand.canPerform', () {
    test('allows combining adjacent root paragraphs', () {
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'p1', text: AttributedText('One')),
        ParagraphNode(id: 'p2', text: AttributedText('Two')),
        ParagraphNode(id: 'p3', text: AttributedText('Three')),
      ]);

      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'p1', secondNodeId: 'p2'),
        isTrue,
      );
    });

    test('allows combining across a skipped node (documented behavior)', () {
      // The resolution loops upward until it finds the first node, so
      // non-selectable nodes in between don't block the combine (the
      // paragraph-combining docs describe exactly this scenario).
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'p1', text: AttributedText('One')),
        ParagraphNode(id: 'p2', text: AttributedText('Two')),
        ParagraphNode(id: 'p3', text: AttributedText('Three')),
      ]);

      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'p1', secondNodeId: 'p3'),
        isTrue,
      );
    });

    test('refuses reversed and unknown references', () {
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'p1', text: AttributedText('One')),
        ParagraphNode(id: 'p2', text: AttributedText('Two')),
      ]);

      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'p2', secondNodeId: 'p1'),
        isFalse,
      );
      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'nope', secondNodeId: 'p2'),
        isFalse,
      );
    });

    test('refuses non-text second nodes', () {
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'p1', text: AttributedText('One')),
        _ResolveCaptureNode(id: 'table', childrenList: [
          ParagraphNode(id: 'c1', text: AttributedText('Cell')),
        ]),
      ]);

      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'p1', secondNodeId: 'table'),
        isFalse,
      );
    });

    test('refuses combining across an isolating composite boundary', () {
      final document = MutableDocument(nodes: [
        _ResolveCaptureNode(
          id: 'iso',
          childrenList: [ParagraphNode(id: 'a1', text: AttributedText('A1'))],
          isIsolatingValue: true,
        ),
        ParagraphNode(id: 'p2', text: AttributedText('Two')),
      ]);

      // 'a1' (inside the isolating composite) and 'p2' (root) belong to
      // different parents, one of them isolating -> combining is refused.
      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'a1', secondNodeId: 'p2'),
        isFalse,
      );
    });

    test('allows combining siblings within the same composite', () {
      final document = MutableDocument(nodes: [
        _ResolveCaptureNode(
          id: 'iso',
          childrenList: [
            ParagraphNode(id: 'a1', text: AttributedText('A1')),
            ParagraphNode(id: 'a2', text: AttributedText('A2')),
          ],
          isIsolatingValue: true,
        ),
      ]);

      // Same parent -> the isolation guard doesn't fire.
      expect(
        CombineParagraphsCommand.canPerform(document, firstNodeId: 'a1', secondNodeId: 'a2'),
        isTrue,
      );
    });
  });

  group('BlockSelector.childOf', () {
    test('matches children of the parent block type', () {
      final document = _bannerDoc();

      final selector = BlockSelector('paragraph').childOf('banner');

      expect(selector.matches(document, document.getNodeById('inner-p')!), isTrue);
    });

    test('does not match nodes outside the parent block type', () {
      final document = _bannerDoc();

      final selector = BlockSelector('paragraph').childOf('banner');

      // A top-level paragraph has no banner parent.
      expect(selector.matches(document, document.getNodeById('top-p')!), isFalse);
    });

    test('combines with the block-type check', () {
      final document = _bannerDoc();

      // Right parent, wrong block type.
      expect(
        BlockSelector('header').childOf('banner').matches(document, document.getNodeById('inner-p')!),
        isFalse,
      );

      // Any block type inside a banner.
      expect(
        BlockSelector.all.childOf('banner').matches(document, document.getNodeById('inner-p')!),
        isTrue,
      );
    });
  });
}

/// Runs the package-internal post-deletion normalization.
List<EditEvent> postProcess({
  required MutableDocument document,
  required List<EditEvent> events,
  NodePath? startPath,
  NodePath? endPath,
}) {
  return document.postProcessCompositeNodesAfterDeletion(
    changes: events,
    startPath: startPath,
    endPath: endPath,
  );
}

/// `banner` composite (blockType 'banner') with one inner paragraph
/// (blockType 'paragraph'), plus a top-level paragraph.
MutableDocument _bannerDoc() {
  return MutableDocument(nodes: [
    _ResolveCaptureNode(
      id: 'banner',
      childrenList: [
        ParagraphNode(
          id: 'inner-p',
          text: AttributedText('Inner'),
          metadata: const {NodeMetadata.blockType: NamedAttribution('paragraph')},
        ),
      ],
      metadata: const {NodeMetadata.blockType: NamedAttribution('banner')},
    ),
    ParagraphNode(
      id: 'top-p',
      text: AttributedText('Top'),
      metadata: const {NodeMetadata.blockType: NamedAttribution('paragraph')},
    ),
  ]);
}

/// A minimal [CompositeNode] whose [resolveWhenChildrenAffected] is
/// configurable through [onResolve].
class _ResolveCaptureNode extends CompositeNode {
  _ResolveCaptureNode({
    required super.id,
    required this.childrenList,
    super.metadata,
    this.onResolve,
    this.isIsolatingValue = false,
  });

  @override
  final List<DocumentNode> childrenList;

  final CompositeNode? Function(
    List<String> removedChildIds,
    List<String> emptiedChildIds,
    bool selectionFlowedThrough,
  )? onResolve;

  final bool isIsolatingValue;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  bool get isIsolating => isIsolatingValue;

  @override
  CompositeNode? resolveWhenChildrenAffected({
    required List<String> removedChildIds,
    required List<String> emptiedChildIds,
    required bool selectionFlowedThrough,
  }) {
    if (onResolve != null) {
      return onResolve!(removedChildIds, emptiedChildIds, selectionFlowedThrough);
    }
    // The CompositeNode default: keep non-empty nodes, remove empty ones.
    return children.isEmpty ? null : this;
  }

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _copyWith(children: childrenList, metadata: {...metadata, ...newProperties});
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _copyWith(children: childrenList, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _copyWith(children: children);
  }

  _ResolveCaptureNode _copyWith({
    required List<DocumentNode> children,
    Map<String, dynamic>? metadata,
  }) {
    return _ResolveCaptureNode(
      id: id,
      childrenList: children,
      metadata: metadata ?? this.metadata,
      onResolve: onResolve,
      isIsolatingValue: isIsolatingValue,
    );
  }
}
