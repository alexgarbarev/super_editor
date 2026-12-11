import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';

/// Unit tests for the fork's composite-aware `MutableDocument` API (the
/// `NodePath` machinery Aleksey added on top of the upstream merge-base):
/// path lookups, leaf traversal, composite-aware insertion/deletion/moving,
/// and composite-aware node lookup modes.
void main() {
  group('MutableDocument composite paths', () {
    test('getNodePathById returns root-level and nested paths', () {
      final document = _compositeDoc();

      expect(document.getNodePathById('first'), NodePath.withNodeId('first'));
      expect(document.getNodePathById('table'), NodePath.withNodeId('table'));
      expect(document.getNodePathById('cell-1'), NodePath(['table', 'cell-1']));
      expect(document.getNodePathById('last'), NodePath.withNodeId('last'));
      expect(document.getNodePathById('nope'), isNull);
    });

    test('getNodeAtPath walks the tree by path', () {
      final document = _compositeDoc();

      expect(document.getNodeAtPath(NodePath.withNodeId('table')), isA<_TestCompositeNode>());
      expect(
        document.getNodeAtPath(NodePath(['table', 'cell-1'])),
        isA<ParagraphNode>(),
      );
      expect(
        (document.getNodeAtPath(NodePath(['table', 'cell-2'])) as ParagraphNode).id,
        'cell-2',
      );
      expect(document.getNodeAtPath(NodePath(['table', 'nope'])), isNull);
    });

    test('getNodeIndexInParent indexes root nodes and composite children', () {
      final document = _compositeDoc();

      // Root-level nodes: index within the document.
      expect(document.getNodeIndexInParentById('first'), 0);
      expect(document.getNodeIndexInParentById('table'), 1);
      expect(document.getNodeIndexInParentById('last'), 2);

      // Composite children: index within the parent's children.
      expect(document.getNodeIndexInParentById('cell-1'), 0);
      expect(document.getNodeIndexInParentById('cell-2'), 1);

      // By path.
      expect(document.getNodeIndexInParentByPath(NodePath(['table', 'cell-2'])), 1);
      expect(document.getNodeIndexInParentByPath(NodePath.withNodeId('table')), 1);

      // By node.
      expect(
        document.getNodeIndexInParent(document.getNodeById('cell-1')!),
        0,
      );
    });

    test('getLeafNodes traverses the document depth-first with paths', () {
      final document = _compositeDoc();

      final leaves = document.getLeafNodes().toList();
      expect(leaves.map((entry) => entry.$2.id), ['first', 'cell-1', 'cell-2', 'last']);
      expect(leaves.map((entry) => entry.$1), [
        NodePath.withNodeId('first'),
        NodePath(['table', 'cell-1']),
        NodePath(['table', 'cell-2']),
        NodePath.withNodeId('last'),
      ]);
    });

    test('getLeafNodes reverses traversal', () {
      final document = _compositeDoc();

      final leaves = document.getLeafNodes(reversed: true).toList();
      expect(leaves.map((entry) => entry.$2.id), ['last', 'cell-2', 'cell-1', 'first']);
    });

    test('getLeafNodes treats empty composites as leaves on demand', () {
      final document = MutableDocument(nodes: [
        ParagraphNode(id: 'p1', text: AttributedText('Hello')),
        _TestCompositeNode(id: 'empty', children: const []),
        ParagraphNode(id: 'p2', text: AttributedText('World')),
      ]);

      // By default an empty composite contributes no leaves.
      expect(
        document.getLeafNodes().map((entry) => entry.$2.id),
        ['p1', 'p2'],
      );

      // With the flag, the empty composite itself is yielded as a leaf.
      expect(
        document
            .getLeafNodes(treatEmptyCompositeNodesAsLeaf: true)
            .map((entry) => entry.$2.id),
        ['p1', 'empty', 'p2'],
      );
    });

    test('getNodesInsideById returns the leaf range, inclusive', () {
      final document = _compositeDoc();

      // Across the whole document.
      expect(
        document.getNodesInsideById('first', 'last').map((n) => n.id),
        ['first', 'cell-1', 'cell-2', 'last'],
      );

      // Within one composite.
      expect(
        document.getNodesInsideById('cell-1', 'cell-2').map((n) => n.id),
        ['cell-1', 'cell-2'],
      );

      // From inside a composite to a root node.
      expect(
        document.getNodesInsideById('cell-2', 'last').map((n) => n.id),
        ['cell-2', 'last'],
      );

      // Reversed anchors still yield document order.
      expect(
        document.getNodesInsideById('cell-2', 'cell-1').map((n) => n.id),
        ['cell-1', 'cell-2'],
      );

      // Same node on both ends.
      expect(
        document.getNodesInsideById('first', 'first').map((n) => n.id),
        ['first'],
      );
    });

    test('getNodesInsideById rejects composite anchors and unknown ids', () {
      final document = _compositeDoc();

      expect(
        () => document.getNodesInsideById('table', 'last'),
        throwsA(isA<Exception>()),
      );
      expect(
        () => document.getNodesInsideById('first', 'table'),
        throwsA(isA<Exception>()),
      );
      expect(
        () => document.getNodesInsideById('nope', 'last'),
        throwsA(isA<Exception>()),
      );
    });

    test('insertNodeAt inserts into a composite parent', () {
      final document = _compositeDoc();

      document.insertNodeAt(
        1,
        ParagraphNode(id: 'cell-new', text: AttributedText('New')),
        parentNodeId: 'table',
      );

      final table = document.getNodeById('table') as _TestCompositeNode;
      expect(table.children.map((c) => c.id), ['cell-1', 'cell-new', 'cell-2']);
      expect(document.getNodePathById('cell-new'), NodePath(['table', 'cell-new']));
      expect(
        (document.getNodeAt(1, parentNodeId: 'table') as ParagraphNode).id,
        'cell-new',
      );
    });

    test('insertNodeAt without a parent inserts at the document level', () {
      final document = _compositeDoc();

      document.insertNodeAt(3, ParagraphNode(id: 'tail', text: AttributedText('Tail')));

      expect(document.getNodeAt(3)?.id, 'tail');
      expect(document.getNodePathById('tail'), NodePath.withNodeId('tail'));
    });

    test('insertNodeBefore/After work inside composites', () {
      final document = _compositeDoc();

      document.insertNodeAfter(
        existingNodeId: 'cell-1',
        newNode: ParagraphNode(id: 'cell-mid', text: AttributedText('Mid')),
      );

      final table = document.getNodeById('table') as _TestCompositeNode;
      expect(table.children.map((c) => c.id), ['cell-1', 'cell-mid', 'cell-2']);

      document.insertNodeBefore(
        existingNodeId: 'cell-2',
        newNode: ParagraphNode(id: 'cell-pre', text: AttributedText('Pre')),
      );
      expect(
        (document.getNodeById('table') as _TestCompositeNode).children.map((c) => c.id),
        ['cell-1', 'cell-mid', 'cell-pre', 'cell-2'],
      );
    });

    test('deleteNodeAtPath removes composite children and reports misses', () {
      final document = _compositeDoc();

      expect(document.deleteNodeAtPath(NodePath(['table', 'cell-1'])), isTrue);
      expect(document.getNodeById('cell-1'), isNull);
      expect(
        (document.getNodeById('table') as _TestCompositeNode).children.map((c) => c.id),
        ['cell-2'],
      );

      // A missing child path reports false.
      expect(document.deleteNodeAtPath(NodePath(['table', 'nope'])), isFalse);
    });

    test('deleteNode removes nodes found through paths', () {
      final document = _compositeDoc();

      expect(document.deleteNode('cell-2'), isTrue);
      expect(document.getNodeById('cell-2'), isNull);
      expect(
        document.getLeafNodes().map((entry) => entry.$2.id),
        ['first', 'cell-1', 'last'],
      );
    });

    test('moveNode reorders composite children without changing paths', () {
      final document = _compositeDoc();

      document.moveNode(nodeId: 'cell-2', targetIndex: 0, parentNodeId: 'table');

      final table = document.getNodeById('table') as _TestCompositeNode;
      expect(table.children.map((c) => c.id), ['cell-2', 'cell-1']);
      // Paths stay valid (ids unchanged, same parent).
      expect(document.getNodePathById('cell-2'), NodePath(['table', 'cell-2']));
      expect(document.getNodeIndexInParentById('cell-2'), 0);
    });

    test('replaceNodeById replaces a composite child in place', () {
      final document = _compositeDoc();

      document.replaceNodeById(
        'cell-1',
        ParagraphNode(id: 'cell-1-replaced', text: AttributedText('Replaced')),
      );

      final table = document.getNodeById('table') as _TestCompositeNode;
      expect(table.children.map((c) => c.id), ['cell-1-replaced', 'cell-2']);
      expect(
        document.getNodePathById('cell-1-replaced'),
        NodePath(['table', 'cell-1-replaced']),
      );
      expect(document.getNodeById('cell-1'), isNull);
    });

    test('replaceNodeById throws for unknown ids', () {
      final document = _compositeDoc();

      expect(
        () => document.replaceNodeById(
          'nope',
          ParagraphNode(id: 'x', text: AttributedText('x')),
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('getNodeBeforeById/AfterById distinguish leaf and same-parent modes', () {
      final document = _compositeDoc();

      // allLeafs: the previous/next LEAF in depth-first document order.
      expect(document.getNodeBeforeById('last', mode: NodeTraverseMode.allLeafs)?.id, 'cell-2');
      expect(document.getNodeAfterById('first', mode: NodeTraverseMode.allLeafs)?.id, 'cell-1');
      expect(document.getNodeBeforeById('first', mode: NodeTraverseMode.allLeafs), isNull);

      // sameParent: the previous/next SIBLING within the same parent.
      expect(document.getNodeBeforeById('last', mode: NodeTraverseMode.sameParent)?.id, 'table');
      expect(document.getNodeAfterById('first', mode: NodeTraverseMode.sameParent)?.id, 'table');
      expect(
        document.getNodeBeforeById('cell-1', mode: NodeTraverseMode.sameParent),
        isNull,
      );
      expect(
        document.getNodeAfterById('cell-1', mode: NodeTraverseMode.sameParent)?.id,
        'cell-2',
      );
    });
  });
}

/// A minimal [CompositeNode] for the tests: a flat list of children.
class _TestCompositeNode extends CompositeNode {
  _TestCompositeNode({
    required String id,
    required List<DocumentNode> children,
    super.metadata,
  })  : _children = List.unmodifiable(children),
        super(id: id);

  final List<DocumentNode> _children;

  @override
  Iterable<DocumentNode> get children => _children;

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _TestCompositeNode(
      id: id,
      children: _children,
      metadata: {...metadata, ...newProperties},
    );
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _TestCompositeNode(id: id, children: _children, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _TestCompositeNode(id: id, children: children, metadata: metadata);
  }
}

/// `first` paragraph, `table` composite with two cell paragraphs, `last`
/// paragraph.
MutableDocument _compositeDoc() {
  return MutableDocument(nodes: [
    ParagraphNode(id: 'first', text: AttributedText('First')),
    _TestCompositeNode(id: 'table', children: [
      ParagraphNode(id: 'cell-1', text: AttributedText('Cell 1')),
      ParagraphNode(id: 'cell-2', text: AttributedText('Cell 2')),
    ]),
    ParagraphNode(id: 'last', text: AttributedText('Last')),
  ]);
}
