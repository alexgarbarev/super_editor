import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';

/// Unit tests for the fork's [NodePath] hierarchy API and the companion
/// helpers added on top of the upstream merge-base (Aleksey's composite-node
/// work). These are characterization pins: they lock the behavior the composite
/// machinery (MutableDocument paths, selection refinement, style selectors)
/// relies on.
void main() {
  group('NodePath', () {
    test('constructs from segments and from a single node id', () {
      final path = NodePath(['a', 'b', 'c']);
      expect(path.length, 3);
      expect(path.first, 'a');
      expect(path.last, 'c');
      expect(path.nodeId, 'c');
      expect(path.rootNodeId, 'a');
      expect(path.isRoot, isFalse);
      expect(path.isNotEmpty, isTrue);

      final rootPath = NodePath.withNodeId('a');
      expect(rootPath.isRoot, isTrue);
      expect(rootPath.parent, isNull);
      expect(rootPath.nodeId, 'a');
    });

    test('rejects empty segments', () {
      expect(
        () => NodePath(['a', '']),
        throwsA(isA<AssertionError>()),
      );
    });

    test('indexes segments and finds node ids', () {
      final path = NodePath(['a', 'b', 'c']);
      expect(path[0], 'a');
      expect(path[2], 'c');
      expect(path.indexOfNodeId('b'), 1);
      expect(path.indexOfNodeId('z'), -1);
      expect(path.toList(), ['a', 'b', 'c']);
    });

    test('walks parent and child links', () {
      final path = NodePath(['a', 'b', 'c']);
      expect(path.parent, NodePath(['a', 'b']));
      expect(path.child('d'), NodePath(['a', 'b', 'c', 'd']));
      expect(NodePath.withNodeId('a').child('b'), NodePath(['a', 'b']));
      expect(NodePath.withNodeId('a').parent, isNull);
    });

    test('reverses segments', () {
      expect(NodePath(['a', 'b', 'c']).reversed.toList(), ['c', 'b', 'a']);
    });

    test('deepestCommonAncestor returns the parent of the common prefix', () {
      // Documented examples (see the method's doc comment):
      //   'a/b/c' and 'a/b/d' -> 'a/b'
      //   'a/b/c' and 'a/b/c' -> 'a/b'
      //   'a/b'   and 'a/c'   -> 'a'
      //   'a'     and 'b'     -> null
      expect(
        NodePath(['a', 'b', 'c']).deepestCommonAncestor(NodePath(['a', 'b', 'd'])),
        NodePath(['a', 'b']),
      );
      expect(
        NodePath(['a', 'b', 'c']).deepestCommonAncestor(NodePath(['a', 'b', 'c'])),
        NodePath(['a', 'b']),
      );
      expect(
        NodePath(['a', 'b']).deepestCommonAncestor(NodePath(['a', 'c'])),
        NodePath(['a']),
      );
      expect(
        NodePath.withNodeId('a').deepestCommonAncestor(NodePath.withNodeId('b')),
        isNull,
      );
      // A root path never has a common ancestor path.
      expect(
        NodePath.withNodeId('a').deepestCommonAncestor(NodePath(['a', 'b'])),
        isNull,
      );
    });

    test('divergingChildrenWith returns the next segment of each path', () {
      final (base, extent) =
          NodePath(['a', 'b', 'c']).divergingChildrenWith(NodePath(['a', 'b', 'd']));
      expect(base, NodePath(['a', 'b', 'c']));
      expect(extent, NodePath(['a', 'b', 'd']));

      // Without a common ancestor, the paths diverge at their roots.
      final (rootBase, rootExtent) =
          NodePath.withNodeId('a').divergingChildrenWith(NodePath.withNodeId('b'));
      expect(rootBase, NodePath.withNodeId('a'));
      expect(rootExtent, NodePath.withNodeId('b'));
    });

    test('equality and hashing are segment-based', () {
      expect(NodePath(['a', 'b']), NodePath(['a', 'b']));
      expect(NodePath(['a', 'b']).hashCode, NodePath(['a', 'b']).hashCode);
      expect(NodePath(['a', 'b']) == NodePath(['a', 'c']), isFalse);
    });

    test('toString joins segments with a slash', () {
      expect(NodePath(['a', 'b', 'c']).toString(), 'a/b/c');
      expect(NodePath.withNodeId('a').toString(), 'a');
    });
  });

  group('NodeTraverseMode', () {
    test('exposes allLeafs and sameParent', () {
      expect(
        NodeTraverseMode.values,
        containsAll(<NodeTraverseMode>[
          NodeTraverseMode.allLeafs,
          NodeTraverseMode.sameParent,
        ]),
      );
    });
  });

  group('DocumentPosition.withPath', () {
    test('keeps a root-path position as-is', () {
      final position = DocumentPosition.withPath(
        nodePath: NodePath.withNodeId('p'),
        nodePosition: const TextNodePosition(offset: 3),
      );
      expect(position.nodeId, 'p');
      expect(position.nodePosition, const TextNodePosition(offset: 3));
    });

    test('wraps intermediate segments into CompositeNodePositions', () {
      final position = DocumentPosition.withPath(
        nodePath: NodePath(['banner', 'cell']),
        nodePosition: const TextNodePosition(offset: 2),
      );
      // The position hangs off the top-level ancestor of the path...
      expect(position.nodeId, 'banner');
      // ...and nests down to the leaf through CompositeNodePositions.
      expect(
        position.nodePosition,
        CompositeNodePosition('cell', const TextNodePosition(offset: 2)),
      );

      // ...so it unwraps back to the leaf position.
      expect(
        position.toLeafPosition(),
        DocumentPosition(nodeId: 'cell', nodePosition: const TextNodePosition(offset: 2)),
      );
    });

    test('wraps multi-level paths level by level', () {
      final position = DocumentPosition.withPath(
        nodePath: NodePath(['root', 'mid', 'leaf']),
        nodePosition: const TextNodePosition(offset: 1),
      );
      expect(position.nodeId, 'root');
      expect(
        position.nodePosition,
        CompositeNodePosition(
          'mid',
          CompositeNodePosition('leaf', const TextNodePosition(offset: 1)),
        ),
      );
      expect(
        position.toLeafPosition(),
        DocumentPosition(nodeId: 'leaf', nodePosition: const TextNodePosition(offset: 1)),
      );
    });
  });
}
