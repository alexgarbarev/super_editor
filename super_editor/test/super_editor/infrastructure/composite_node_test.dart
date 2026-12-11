import 'package:flutter/material.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:super_editor/super_editor.dart';

/// Unit tests for the fork's [CompositeNode] family: node/child access,
/// composite positions and selections, content copying, structural
/// copy-and-replace, and the deletion-resolution hook defaults.
void main() {
  group('CompositeNode child access', () {
    test('looks up children by index and id', () {
      final node = _tableNode();

      expect(node.getChildAt(0).id, 'c1');
      expect(node.getChildAt(2).id, 'c3');
      expect(node.getChildByNodeId('c2')?.id, 'c2');
      expect(node.getChildByNodeId('nope'), isNull);
      expect(node.getChildIndexByNodeId('c2'), 1);
      expect(node.getChildIndexByNodeId('nope'), -1);
    });

    test('getChild recurses into nested composites', () {
      final cell = _TestCompositeNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p', text: AttributedText('Hello')),
      ]);
      final table = _TestCompositeNode(id: 'table', childrenList: [cell]);

      // Leaf position inside the nested paragraph.
      final leafPosition = CompositeNodePosition(
        'cell',
        CompositeNodePosition('p', const TextNodePosition(offset: 2)),
      );
      expect(table.getChild(leafPosition).id, 'p');

      // Position at the composite child itself.
      expect(
        table.getChild(CompositeNodePosition('cell', const TextNodePosition(offset: 0))).id,
        'cell',
      );
    });
  });

  group('CompositeNode positions', () {
    test('reports beginning and end positions from the first and last children', () {
      final node = _tableNode(); // c1 'Hello', c2 'World', c3 '!!!'

      expect(
        node.beginningPosition,
        CompositeNodePosition('c1', const TextNodePosition(offset: 0)),
      );
      expect(
        node.endPosition,
        CompositeNodePosition('c3', const TextNodePosition(offset: 3)),
      );
    });

    test('contains composite positions of its children', () {
      final node = _tableNode();

      expect(
        node.containsPosition(CompositeNodePosition('c1', const TextNodePosition(offset: 2))),
        isTrue,
      );
      // A non-composite position is never contained.
      expect(node.containsPosition(const TextNodePosition(offset: 0)), isFalse);
      // An unknown child is never contained.
      expect(
        node.containsPosition(CompositeNodePosition('nope', const TextNodePosition(offset: 0))),
        isFalse,
      );
    });

    test('selects upstream and downstream positions by child index', () {
      final node = _tableNode();

      final first = CompositeNodePosition('c1', const TextNodePosition(offset: 2));
      final second = CompositeNodePosition('c2', const TextNodePosition(offset: 1));

      expect(node.selectUpstreamPosition(first, second), first);
      expect(node.selectUpstreamPosition(second, first), first);
      expect(node.selectDownstreamPosition(first, second), second);
      expect(node.selectDownstreamPosition(second, first), second);
    });

    test('delegates same-child comparisons to the child node', () {
      final node = _tableNode();

      final a = CompositeNodePosition('c1', const TextNodePosition(offset: 0));
      final b = CompositeNodePosition('c1', const TextNodePosition(offset: 3));

      expect(node.selectUpstreamPosition(a, b), a);
      expect(node.selectDownstreamPosition(a, b), b);
    });

    test('throws for non-composite positions', () {
      final node = _tableNode();

      expect(
        () => node.selectUpstreamPosition(
          const TextNodePosition(offset: 0),
          const TextNodePosition(offset: 1),
        ),
        throwsA(isA<Exception>()),
      );
      expect(
        () => node.selectDownstreamPosition(
          const TextNodePosition(offset: 0),
          CompositeNodePosition('c1', const TextNodePosition(offset: 0)),
        ),
        throwsA(isA<Exception>()),
      );
    });

    test('computes a composite selection from two composite positions', () {
      final node = _tableNode();

      final base = CompositeNodePosition('c1', const TextNodePosition(offset: 1));
      final extent = CompositeNodePosition('c2', const TextNodePosition(offset: 3));

      // NOTE: CompositeNodeSelection has no value equality (identity-based),
      // so the fields are compared individually.
      final selection = node.computeSelection(base: base, extent: extent);

      expect(selection, isA<CompositeNodeSelection>());
      expect((selection as CompositeNodeSelection).base, base);
      expect(selection.extent, extent);
    });
  });

  group('CompositeNode copyContent', () {
    test('copies the selected children content, joining with newlines', () {
      final node = _TestCompositeNode(id: 'table', childrenList: [
        ParagraphNode(id: 'c1', text: AttributedText('Hello')),
        ParagraphNode(id: 'c2', text: AttributedText('World')),
        ParagraphNode(id: 'c3', text: AttributedText('!!!')),
      ]);

      // First child partial, middle child whole, last child partial.
      final selection = CompositeNodeSelection(
        base: CompositeNodePosition('c1', const TextNodePosition(offset: 1)),
        extent: CompositeNodePosition('c3', const TextNodePosition(offset: 2)),
      );

      expect(node.copyContent(selection), 'ello\nWorld\n!!');
    });

    test('copies a two-child partial selection', () {
      final node = _tableNode(); // c1 'Hello', c2 'World'

      final selection = CompositeNodeSelection(
        base: CompositeNodePosition('c1', const TextNodePosition(offset: 1)),
        extent: CompositeNodePosition('c2', const TextNodePosition(offset: 3)),
      );

      expect(node.copyContent(selection), 'ello\nWor');
    });

    test('returns null for non-composite selections', () {
      final node = _tableNode();

      // A node selection that isn't a CompositeNodeSelection.
      final selection = _SimpleNodeSelection(
        const TextNodePosition(offset: 0),
        const TextNodePosition(offset: 2),
      );

      expect(node.copyContent(selection), isNull);
    });
  });

  group('CompositeNode copyAndReplaceLeafChildren', () {
    test('replaces children when the path points at the node itself', () {
      final node = _tableNode();

      final result = node.copyAndReplaceLeafChildren(
        nodePath: NodePath.withNodeId('table'),
        childrenReplacer: (parent, children) => children.take(1).toList(),
      );

      expect(result, isA<_TestCompositeNode>());
      expect((result as _TestCompositeNode).children.map((c) => c.id), ['c1']);
    });

    test('replaces children of a nested composite and rebuilds the parents', () {
      final cell = _TestCompositeNode(id: 'cell', childrenList: [
        ParagraphNode(id: 'p1', text: AttributedText('One')),
        ParagraphNode(id: 'p2', text: AttributedText('Two')),
      ]);
      final other = ParagraphNode(id: 'other', text: AttributedText('Other'));
      final table = _TestCompositeNode(id: 'table', childrenList: [cell, other]);

      final result = table.copyAndReplaceLeafChildren(
        nodePath: NodePath(['table', 'cell']),
        childrenReplacer: (parent, children) => children.reversed.toList(),
      ) as _TestCompositeNode;

      // The table was rebuilt...
      expect(result.id, 'table');
      expect(result.children.length, 2);
      // ...with the cell replaced by a new instance (children reversed)...
      final newCell = result.children.first;
      expect(newCell, isA<_TestCompositeNode>());
      expect((newCell as _TestCompositeNode).children.map((c) => c.id), ['p2', 'p1']);
      expect(newCell, isNot(same(cell)));
      // ...and the untouched sibling preserved.
      expect(result.children.last.id, 'other');
    });

    test('throws when the path crosses a non-composite node', () {
      final node = _tableNode();

      expect(
        () => node.copyAndReplaceLeafChildren(
          nodePath: NodePath(['table', 'c1', 'deep']),
          childrenReplacer: (parent, children) => children,
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('CompositeNode resolveWhenChildrenAffected', () {
    test('keeps non-empty nodes and removes empty ones by default', () {
      final nonEmpty = _tableNode();
      final empty = _TestCompositeNode(id: 'empty', childrenList: const []);

      expect(
        nonEmpty.resolveWhenChildrenAffected(
          removedChildIds: const [],
          emptiedChildIds: const [],
          selectionFlowedThrough: false,
        ),
        same(nonEmpty),
      );
      expect(
        empty.resolveWhenChildrenAffected(
          removedChildIds: const [],
          emptiedChildIds: const [],
          selectionFlowedThrough: false,
        ),
        isNull,
      );
    });

    test('honors custom resolutions: remove, replace, keep', () {
      final node = _CustomResolveNode(id: 'table', childrenList: [
        ParagraphNode(id: 'c1', text: AttributedText('Hello')),
      ]);

      // Remove.
      expect(
        node.resolveWhenChildrenAffected(
          removedChildIds: const ['c1'],
          emptiedChildIds: const [],
          selectionFlowedThrough: false,
        ),
        isNull,
      );

      // Replace with a transformed version.
      final replaced = node.resolveWhenChildrenAffected(
        removedChildIds: const [],
        emptiedChildIds: const ['c1'],
        selectionFlowedThrough: false,
      );
      expect(replaced, isA<_CustomResolveNode>());
      expect((replaced as _CustomResolveNode).children.length, 0);

      // Keep.
      expect(
        node.resolveWhenChildrenAffected(
          removedChildIds: const [],
          emptiedChildIds: const [],
          selectionFlowedThrough: false,
        ),
        same(node),
      );
    });

    test('receives the selectionFlowedThrough flag', () {
      bool? receivedFlag;
      final node = _FlagCapturingNode(
        id: 'table',
        childrenList: [ParagraphNode(id: 'c1', text: AttributedText('Hello'))],
        onResolve: (flowedThrough) => receivedFlag = flowedThrough,
      );

      node.resolveWhenChildrenAffected(
        removedChildIds: const ['c1'],
        emptiedChildIds: const [],
        selectionFlowedThrough: true,
      );
      expect(receivedFlag, isTrue);
    });
  });

  group('CompositeNode hooks and validation', () {
    test('rejects duplicated child ids', () {
      expect(
        () => _TestCompositeNode(id: 'table', childrenList: [
          ParagraphNode(id: 'dup', text: AttributedText('A')),
          ParagraphNode(id: 'dup', text: AttributedText('B')),
        ]),
        throwsA(isA<AssertionError>()),
      );
    });

    test('exposes the isolating and selection-shortcut hooks', () {
      final node = _TestCompositeNode(
        id: 'table',
        childrenList: [
          ParagraphNode(id: 'c1', text: AttributedText('Hello')),
          ParagraphNode(id: 'c2', text: AttributedText('World')),
        ],
        isIsolatingValue: true,
        selectedChildrenBetweenResult: const ['c1', 'c2'],
      );

      expect(node.isIsolating, isTrue);
      expect(node.getSelectedChildrenBetween('c1', 'c2'), ['c1', 'c2']);
    });

    test('defaults: not isolating, no child shortcut, no position adjustments', () {
      final node = _tableNode();

      expect(node.isIsolating, isFalse);
      expect(node.getSelectedChildrenBetween('c1', 'c2'), isNull);
      expect(
        node.adjustUpstreamPosition(
          upstreamPosition: CompositeNodePosition('c1', const TextNodePosition(offset: 0)),
        ),
        isNull,
      );
      expect(
        node.adjustDownstreamPosition(
          downstreamPosition: CompositeNodePosition('c1', const TextNodePosition(offset: 0)),
        ),
        isNull,
      );
    });
  });

  group('CompositeNodePosition', () {
    test('moves within a child, keeping the child id', () {
      final position = CompositeNodePosition('c1', const TextNodePosition(offset: 2));
      final moved = position.moveWithinChild(const TextNodePosition(offset: 0));

      expect(moved, CompositeNodePosition('c1', const TextNodePosition(offset: 0)));
      expect(position.childNodeId, 'c1');
    });

    test('projects a leaf position up into a parent composite', () {
      final projected = CompositeNodePosition.projectPositionIntoParent(
        'root',
        NodePath(['root', 'mid', 'leaf']),
        const TextNodePosition(offset: 3),
      );

      expect(
        projected,
        CompositeNodePosition(
          'mid',
          CompositeNodePosition('leaf', const TextNodePosition(offset: 3)),
        ),
      );
    });

    test('throws when the parent is not an ancestor, or is the leaf itself', () {
      expect(
        () => CompositeNodePosition.projectPositionIntoParent(
          'other',
          NodePath(['root', 'mid', 'leaf']),
          const TextNodePosition(offset: 0),
        ),
        throwsA(isA<Exception>()),
      );
      // The "parent is the leaf itself" case is guarded by an assert.
      expect(
        () => CompositeNodePosition.projectPositionIntoParent(
          'leaf',
          NodePath(['root', 'mid', 'leaf']),
          const TextNodePosition(offset: 0),
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('compares by child id and child position', () {
      final a = CompositeNodePosition('c1', const TextNodePosition(offset: 2));
      final b = CompositeNodePosition('c1', const TextNodePosition(offset: 2));
      final c = CompositeNodePosition('c2', const TextNodePosition(offset: 2));

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.isEquivalentTo(b), isTrue);
      expect(a == c, isFalse);
      expect(a.toString(), contains('c1'));
    });
  });

  group('CompositeNodeSelection', () {
    test('collapsed selection repeats the position', () {
      final position = CompositeNodePosition('c1', const TextNodePosition(offset: 1));
      final selection = CompositeNodeSelection.collapsed(position);

      expect(selection.base, position);
      expect(selection.extent, position);
    });
  });

  group('CompositeNodeViewModel', () {
    test('copies its children on construction', () {
      final child = _TestLeafViewModel(nodeId: 'c1');
      final vm = CompositeNodeViewModel(nodeId: 'table', children: [child]);

      expect(vm.children.length, 1);
      expect(vm.children.first, isNot(same(child)));
      expect(vm.children.first.nodeId, 'c1');
    });

    test('copy carries the layout properties over', () {
      final vm = CompositeNodeViewModel(
        nodeId: 'table',
        createdAt: DateTime.fromMillisecondsSinceEpoch(123),
        maxWidth: 300,
        padding: const EdgeInsets.all(8),
        children: [_TestLeafViewModel(nodeId: 'c1')],
      );
      vm.opacity = 0.5;

      final copy = vm.copy() as CompositeNodeViewModel;

      expect(copy.nodeId, 'table');
      expect(copy.createdAt, vm.createdAt);
      expect(copy.maxWidth, 300);
      expect(copy.padding, const EdgeInsets.all(8));
      expect(copy.opacity, 0.5);
      expect(copy.children.length, 1);
    });

    test('equality is children-based', () {
      CompositeNodeViewModel build() => CompositeNodeViewModel(nodeId: 'table', children: [
            _TestLeafViewModel(nodeId: 'c1'),
            _TestLeafViewModel(nodeId: 'c2'),
          ]);

      expect(build(), build());
      expect(build().hashCode, build().hashCode);

      final different = CompositeNodeViewModel(nodeId: 'table', children: [
        _TestLeafViewModel(nodeId: 'c1'),
      ]);
      expect(build() == different, isFalse);
    });

    test('hasSameChildrenStructure checks the tree shape recursively', () {
      CompositeNodeViewModel shapeA() => CompositeNodeViewModel(nodeId: 'a', children: [
            CompositeNodeViewModel(nodeId: 'a1', children: [
              _TestLeafViewModel(nodeId: 'a1x'),
            ]),
            _TestLeafViewModel(nodeId: 'a2'),
          ]);
      CompositeNodeViewModel shapeB() => CompositeNodeViewModel(nodeId: 'b', children: [
            CompositeNodeViewModel(nodeId: 'b1', children: [
              _TestLeafViewModel(nodeId: 'b1x'),
            ]),
            _TestLeafViewModel(nodeId: 'b2'),
          ]);

      // Same structure (different ids) -> true.
      expect(shapeA().hasSameChildrenStructure(shapeB()), isTrue);

      // Different child count -> false.
      expect(
        shapeA().hasSameChildrenStructure(CompositeNodeViewModel(nodeId: 'b', children: [
              _TestLeafViewModel(nodeId: 'b1'),
            ])),
        isFalse,
      );

      // Different runtime types at the same position -> false.
      expect(
        shapeA().hasSameChildrenStructure(CompositeNodeViewModel(nodeId: 'b', children: [
              CompositeNodeViewModel(nodeId: 'b1', children: [
                CompositeNodeViewModel(nodeId: 'b1x', children: const []),
              ]),
              _TestLeafViewModel(nodeId: 'b2'),
            ])),
        isFalse,
      );

      // Different nested structure -> false.
      expect(
        shapeA().hasSameChildrenStructure(CompositeNodeViewModel(nodeId: 'b', children: [
              _TestLeafViewModel(nodeId: 'b1'),
              _TestLeafViewModel(nodeId: 'b2'),
            ])),
        isFalse,
      );
    });

    test('hasSameChildren compares children lists', () {
      CompositeNodeViewModel build() => CompositeNodeViewModel(nodeId: 'a', children: [
            _TestLeafViewModel(nodeId: 'c1'),
          ]);

      expect(build().hasSameChildren(build()), isTrue);
      expect(
        build().hasSameChildren(CompositeNodeViewModel(nodeId: 'a', children: [
              _TestLeafViewModel(nodeId: 'other'),
            ])),
        isFalse,
      );
    });

    test('applies selection to children by default', () {
      final vm = CompositeNodeViewModel(nodeId: 'a', children: [
        _TestLeafViewModel(nodeId: 'c1'),
      ]);

      expect(vm.shouldApplySelectionToChildren(), isTrue);
    });
  });

  group('CompositeNodeChildTextContent', () {
    test('carries the child id and its text', () {
      final content = CompositeNodeChildTextContent('c1', 'Hello');
      expect(content.childNodeId, 'c1');
      expect(content.text, 'Hello');
    });
  });
}

/// A table-like composite: cells `c1` ('Hello'), `c2` ('World'), `c3` ('!!!').
_TestCompositeNode _tableNode() {
  return _TestCompositeNode(id: 'table', childrenList: [
    ParagraphNode(id: 'c1', text: AttributedText('Hello')),
    ParagraphNode(id: 'c2', text: AttributedText('World')),
    ParagraphNode(id: 'c3', text: AttributedText('!!!')),
  ]);
}

/// A minimal configurable [CompositeNode] for the tests.
class _TestCompositeNode extends CompositeNode {
  _TestCompositeNode({
    required super.id,
    required this.childrenList,
    super.metadata,
    this.isIsolatingValue = false,
    this.selectedChildrenBetweenResult,
    this.upstreamAdjustment,
    this.downstreamAdjustment,
  });

  @override
  final List<DocumentNode> childrenList;

  final bool isIsolatingValue;
  final List<String>? selectedChildrenBetweenResult;
  final CompositeNodePosition? Function(
    CompositeNodePosition upstreamPosition,
    CompositeNodePosition? downstreamPosition,
  )? upstreamAdjustment;
  final CompositeNodePosition? Function(
    CompositeNodePosition downstreamPosition,
    CompositeNodePosition? upstreamPosition,
  )? downstreamAdjustment;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  bool get isIsolating => isIsolatingValue;

  @override
  List<String>? getSelectedChildrenBetween(String upstreamChildId, String downstreamChildId) =>
      selectedChildrenBetweenResult;

  @override
  CompositeNodePosition? adjustUpstreamPosition({
    required CompositeNodePosition upstreamPosition,
    CompositeNodePosition? downstreamPosition,
  }) =>
      upstreamAdjustment?.call(upstreamPosition, downstreamPosition);

  @override
  CompositeNodePosition? adjustDownstreamPosition({
    required CompositeNodePosition downstreamPosition,
    CompositeNodePosition? upstreamPosition,
  }) =>
      downstreamAdjustment?.call(downstreamPosition, upstreamPosition);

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

  _TestCompositeNode _copyWith({
    required List<DocumentNode> children,
    Map<String, dynamic>? metadata,
  }) {
    return _TestCompositeNode(
      id: id,
      childrenList: children,
      metadata: metadata ?? this.metadata,
      isIsolatingValue: isIsolatingValue,
      selectedChildrenBetweenResult: selectedChildrenBetweenResult,
      upstreamAdjustment: upstreamAdjustment,
      downstreamAdjustment: downstreamAdjustment,
    );
  }
}

/// A composite whose [CompositeNode.resolveWhenChildrenAffected] is
/// configurable: remove / replace-with-empty / keep.
class _CustomResolveNode extends CompositeNode {
  _CustomResolveNode({required super.id, required this.childrenList, super.metadata});

  @override
  final List<DocumentNode> childrenList;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  CompositeNode? resolveWhenChildrenAffected({
    required List<String> removedChildIds,
    required List<String> emptiedChildIds,
    required bool selectionFlowedThrough,
  }) {
    if (removedChildIds.isNotEmpty) {
      return null; // Remove the node.
    }
    if (emptiedChildIds.isNotEmpty) {
      return copyWithChildren(const []); // Transform to an empty version.
    }
    return this; // Keep.
  }

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _CustomResolveNode(id: id, childrenList: childrenList, metadata: {...metadata, ...newProperties});
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _CustomResolveNode(id: id, childrenList: childrenList, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _CustomResolveNode(id: id, childrenList: children, metadata: metadata);
  }
}

/// A composite that records the `selectionFlowedThrough` flag it receives.
class _FlagCapturingNode extends CompositeNode {
  _FlagCapturingNode({
    required super.id,
    required this.childrenList,
    required this.onResolve,
    super.metadata,
  });

  @override
  final List<DocumentNode> childrenList;
  final void Function(bool selectionFlowedThrough) onResolve;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  CompositeNode? resolveWhenChildrenAffected({
    required List<String> removedChildIds,
    required List<String> emptiedChildIds,
    required bool selectionFlowedThrough,
  }) {
    onResolve(selectionFlowedThrough);
    return this;
  }

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _FlagCapturingNode(id: id, childrenList: childrenList, onResolve: onResolve, metadata: {...metadata, ...newProperties});
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _FlagCapturingNode(id: id, childrenList: childrenList, onResolve: onResolve, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _FlagCapturingNode(id: id, childrenList: children, onResolve: onResolve, metadata: metadata);
  }
}

/// A minimal concrete leaf view model for [CompositeNodeViewModel] tests.
class _TestLeafViewModel extends SingleColumnLayoutComponentViewModel {
  _TestLeafViewModel({
    required super.nodeId,
    super.createdAt,
    super.padding = EdgeInsets.zero,
  });

  @override
  SingleColumnLayoutComponentViewModel copy() {
    return _TestLeafViewModel(nodeId: nodeId, createdAt: createdAt, padding: padding);
  }
}

/// A minimal [NodeSelection] that isn't a composite selection.
class _SimpleNodeSelection implements NodeSelection {
  const _SimpleNodeSelection(this.base, this.extent);

  @override
  final NodePosition base;

  @override
  final NodePosition extent;
}
