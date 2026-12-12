import 'dart:math' show max, min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_test_robots/flutter_test_robots.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';

/// Behavior tests for the composite-table demo mechanics
/// (example/lib/main_table_composite_component.dart): a composite table
/// renders, cells are editable, Tab navigates between cells (wrapping rows),
/// Shift+Arrow selects cell ranges, emptied cells keep a placeholder
/// paragraph, and deleting a selection across the whole table removes it.
///
/// The demo's screen types are file-private, so the tests replicate the demo's
/// mechanics with test-local types: a `_TableNode` (grid selection + whole-table
/// removal) and `_TableCellNode` (isolating + empty-cell placeholder), rendered
/// through a grid component with the demo's directional navigation.
void main() {
  group('SuperEditor composite table', () {
    testWidgets('renders the table cells', (tester) async {
      await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .autoFocus(false)
          .pump();

      // Cell paragraphs nested two composites deep (table > cell > paragraph)
      // all render.
      expect(
        SuperEditorInspector.findTextInComponent('cell-0-0-p0').toPlainText(),
        'First cell',
      );
      expect(
        SuperEditorInspector.findTextInComponent('cell-0-0-p1').toPlainText(),
        'New Paragraph',
      );
      expect(
        SuperEditorInspector.findTextInComponent('cell-1-2-p').toPlainText(),
        'C12',
      );
      // The surrounding paragraphs render too.
      expect(
        SuperEditorInspector.findTextInComponent('header').toPlainText(),
        'Table demo',
      );
      expect(
        SuperEditorInspector.findTextInComponent('footer').toPlainText(),
        'Footer',
      );
    });

    testWidgets('types inside a table cell', (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      await tester.placeCaretInParagraph('cell-1-0-p', 0);
      await tester.typeKeyboardText('X');

      final document = testContext.findEditContext().document;
      expect(
        (document.getNodeById('cell-1-0-p') as ParagraphNode).text.toPlainText(),
        'XC10',
      );
    });

    testWidgets('Tab moves the caret to the next cell', (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .withAddedKeyboardActions(prepend: [tabToNextCell])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      await tester.placeCaretInParagraph('cell-0-0-p0', 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      // The caret landed at the beginning of the next cell's paragraph.
      expect(
        SuperEditorInspector.findDocumentSelection(),
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: 'cell-0-1-p',
            nodePosition: const TextNodePosition(offset: 0),
          ),
        ),
      );
    });

    testWidgets('Shift+Tab moves the caret to the previous cell', (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .withAddedKeyboardActions(prepend: [tabToNextCell])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      await tester.placeCaretInParagraph('cell-0-1-p', 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(
        SuperEditorInspector.findDocumentSelection(),
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: 'cell-0-0-p1', // The END of the previous cell (which has 2 paragraphs).
            nodePosition: const TextNodePosition(offset: 13),
          ),
        ),
      );
    });

    testWidgets('Tab wraps from the last column to the next row', (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .withAddedKeyboardActions(prepend: [tabToNextCell])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // cell-0-2 is the last column of row 0 -> Tab wraps to cell-1-0.
      await tester.placeCaretInParagraph('cell-0-2-p', 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      expect(
        SuperEditorInspector.findDocumentSelection(),
        DocumentSelection.collapsed(
          position: DocumentPosition(
            nodeId: 'cell-1-0-p',
            nodePosition: const TextNodePosition(offset: 0),
          ),
        ),
      );
    });

    testWidgets('Shift+Arrow at the cell edge selects the cell range',
        (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .withAddedKeyboardActions(prepend: [
        shiftPlusArrowToSelectCellsInsideOrGoOutside,
        shiftPlusArrowThroughTableToSelectByRow,
      ])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // The caret sits at the END of the cell's last paragraph — the edge,
      // where the cell jump fires.
      await tester.placeCaretInParagraph('cell-0-0-p1', 13);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      // The selection spans from the first cell's beginning to the next
      // cell's end, wrapped in AdjustedDocumentSelection (shift-friendly).
      final selection = testContext.composer.selection!;
      expect(selection, isA<AdjustedDocumentSelection>());
      expect(
        selection.base,
        DocumentPosition(
          nodeId: 'cell-0-0-p0',
          nodePosition: const TextNodePosition(offset: 0),
        ),
      );
      expect(
        selection.extent,
        DocumentPosition(
          nodeId: 'cell-0-1-p',
          nodePosition: const TextNodePosition(offset: 3),
        ),
      );
    });

    testWidgets(
        'Shift+Arrow mid-text extends the selection in-text (no cell jump)',
        (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .withAddedKeyboardActions(prepend: [
        shiftPlusArrowToSelectCellsInsideOrGoOutside,
        shiftPlusArrowThroughTableToSelectByRow,
      ])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // The caret sits MID-TEXT: the cell jump doesn't fire, the default
      // in-text extension runs instead.
      await tester.placeCaretInParagraph('cell-0-0-p0', 3);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      final selection = testContext.composer.selection!;
      // The selection stays inside the same paragraph, extended by a char.
      expect(selection.base.nodeId, 'cell-0-0-p0');
      expect(selection.extent.nodeId, 'cell-0-0-p0');
      expect(
        (selection.extent.nodePosition as TextNodePosition).offset,
        greaterThan((selection.base.nodePosition as TextNodePosition).offset),
      );
    });

    testWidgets('emptied cells keep a placeholder paragraph', (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // Select BOTH paragraphs of cell-0-0 and delete them.
      await tester.placeCaretInParagraph('footer', 0);
      testContext.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(
            base: DocumentPosition(
              nodeId: 'cell-0-0-p0',
              nodePosition: const TextNodePosition(offset: 0),
            ),
            extent: DocumentPosition(
              nodeId: 'cell-0-0-p1',
              nodePosition: const TextNodePosition(offset: 13),
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
      await tester.pump();

      await tester.pressBackspace();

      // The cell survived: its children were replaced by an empty
      // placeholder paragraph (the demo's cell resolution).
      final cell = testContext.findEditContext().document.getNodeById('cell-0-0');
      expect(cell, isA<_TableCellNode>());
      final children = (cell as _TableCellNode).children.toList();
      expect(children.length, 1);
      expect(
        (children.first as ParagraphNode).text.toPlainText(),
        '',
      );
    });

    testWidgets(
        'deleting a selection across the whole table empties every cell '
        '(the whole-table removal is blocked by the caret-paragraph reinsertion)',
        (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_tableDoc())
          .withAddedComponents([_TableComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // Select from the very first cell paragraph to the very last one.
      await tester.placeCaretInParagraph('footer', 0);
      testContext.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(
            base: DocumentPosition(
              nodeId: 'cell-0-0-p0',
              nodePosition: const TextNodePosition(offset: 0),
            ),
            extent: DocumentPosition(
              nodeId: 'cell-1-2-p',
              nodePosition: const TextNodePosition(offset: 3),
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
      await tester.pump();

      await tester.pressBackspace();

      final document = testContext.findEditContext().document;

      // FINDING (2026-12-12): the table SURVIVES this deletion. Every paragraph
      // is deleted, and every cell resolves to an empty placeholder — except
      // the first one: DeleteContentCommand's "caret place" reinsertion
      // (wereAllDeletableNodesInRangeDeleted -> insertNodeAt with the start
      // node's path, multi_node_editing.dart) puts an empty paragraph BACK into
      // the first cell, so that cell is not "emptied", and the table's
      // whole-table removal check (emptiedChildIds.length == children.length)
      // fails 5/6. No leaf-position selection can remove the table in the
      // current fork: full coverage triggers the reinsertion, partial coverage
      // leaves a residual paragraph in an edge cell.
      // Pinned as the CURRENT behavior — if the fork fixes the reinsertion for
      // composite ranges, update this test to expect the table removal.
      final table = document.getNodeById('table');
      expect(table, isA<_TableNode>());
      final cells = (table as _TableNode).children.toList();
      expect(cells.length, 6);
      for (final cell in cells) {
        final children = (cell as _TableCellNode).children.toList();
        expect(
          children.length,
          1,
          reason: 'cell ${cell.id} keeps exactly one paragraph',
        );
        expect(
          (children.first as ParagraphNode).text.toPlainText(),
          '',
          reason: 'cell ${cell.id} paragraph is empty (placeholder or reinserted caret)',
        );
      }

      // The surrounding content survived.
      expect(document.getNodeById('header'), isNotNull);
      expect(document.getNodeById('footer'), isNotNull);
    });
  });

  // Aleksey's deletion-scenario list (PR #2830 comment, 2026-12-11): pin how
  // the CURRENT fork behaves for each selection shape. The outcome hinges on
  // whether the selection's ENDPOINT nodes are fully or partially covered:
  // full coverage triggers DeleteContentCommand's caret-paragraph reinsertion
  // (which lands back inside the first cell and blocks whole-table removal),
  // partial coverage leaves no reinsertion inside the table (so the table CAN
  // be removed when every cell empties).

  group('table content deletion scenarios (characterization)', () {
    testWidgets('D1: deleting all content inside a cell keeps the caret inside',
        (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Select BOTH paragraphs of cell-0-0 and delete them.
      await tester.placeCaretInParagraph('footer', 0);
      _selectRange(
        testContext,
        from: ('cell-0-0-p0', 0),
        to: ('cell-0-0-p1', 13),
      );
      await tester.pump();
      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // The cell survived with a single empty paragraph (the reinserted caret
      // paragraph); the caret stayed INSIDE the cell — no escape, no jump.
      final cell = document.getNodeById('cell-0-0') as _TableCellNode;
      final children = cell.children.toList();
      expect(children.length, 1);
      expect((children.first as ParagraphNode).text.toPlainText(), '');
      final selection = testContext.composer.selection!;
      expect(
        selection.extent.nodeId,
        'cell-0-0-p0',
        reason: 'the caret must stay inside the cell',
      );
    });

    testWidgets('D2: selecting a whole row and deleting empties the row cells, '
        'the table survives', (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Select the whole first row (all three cells).
      await tester.placeCaretInParagraph('footer', 0);
      _selectRange(
        testContext,
        from: ('cell-0-0-p0', 0),
        to: ('cell-0-2-p', 3),
      );
      await tester.pump();
      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // The table survived (only 3 of 6 cells emptied).
      final table = document.getNodeById('table');
      expect(table, isA<_TableNode>());

      // Row 0 cells: each keeps exactly one empty paragraph.
      for (final cellId in ['cell-0-0', 'cell-0-1', 'cell-0-2']) {
        final children = (document.getNodeById(cellId) as _TableCellNode).children.toList();
        expect(children.length, 1, reason: '$cellId keeps one paragraph');
        expect((children.first as ParagraphNode).text.toPlainText(), '',
            reason: '$cellId paragraph is empty');
      }
      // Row 1 is untouched.
      expect(
        (document.getNodeById('cell-1-0-p') as ParagraphNode).text.toPlainText(),
        'C10',
      );
      expect(
        (document.getNodeById('cell-1-1-p') as ParagraphNode).text.toPlainText(),
        'C11',
      );
      expect(
        (document.getNodeById('cell-1-2-p') as ParagraphNode).text.toPlainText(),
        'C12',
      );
    });

    testWidgets('D4: selecting a column and deleting empties only that column',
        (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Select the first column (both rows): the rectangle filter in
      // getNodesInsideById limits the deletion to column-0 cells.
      await tester.placeCaretInParagraph('footer', 0);
      _selectRange(
        testContext,
        from: ('cell-0-0-p0', 0),
        to: ('cell-1-0-p', 3),
      );
      await tester.pump();
      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // The table survived.
      expect(document.getNodeById('table'), isA<_TableNode>());

      // Column 0 cells: empty paragraphs.
      for (final cellId in ['cell-0-0', 'cell-1-0']) {
        final children = (document.getNodeById(cellId) as _TableCellNode).children.toList();
        expect(children.length, 1, reason: '$cellId keeps one paragraph');
        expect((children.first as ParagraphNode).text.toPlainText(), '',
            reason: '$cellId paragraph is empty');
      }
      // The other columns are untouched.
      expect(
        (document.getNodeById('cell-0-1-p') as ParagraphNode).text.toPlainText(),
        'C01',
      );
      expect(
        (document.getNodeById('cell-1-1-p') as ParagraphNode).text.toPlainText(),
        'C11',
      );
    });

    testWidgets('D5: a selection running through the table from before to '
        'after it REMOVES the table', (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Select from mid-header to mid-footer: the endpoints are PARTIAL, so no
      // caret-paragraph reinsertion lands inside the table; every cell empties
      // into a placeholder and the table's whole-table resolution fires.
      await tester.placeCaretInParagraph('footer', 0);
      _selectRange(
        testContext,
        from: ('header', 5),
        to: ('footer', 3),
      );
      await tester.pump();
      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // The table is GONE.
      expect(document.getNodeById('table'), isNull);
      // The endpoint paragraphs: both survive the deletion as TEXTNODES and
      // the command MERGES them (standard full-range deletion behavior): the
      // header keeps its residual text and absorbs the footer's remainder
      // ('Table' + 'ter' = 'Tableter'); the footer node is gone.
      expect(
        (document.getNodeById('header') as ParagraphNode).text.toPlainText(),
        'Tableter',
      );
      expect(document.getNodeById('footer'), isNull);
    });

    testWidgets('D6: backspace at the beginning of a cell does not escape or '
        'merge into the previous cell (isolation)', (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Caret at the very beginning of cell-0-1's paragraph; the previous
      // leaf belongs to the PREVIOUS cell (an isolating composite).
      await tester.placeCaretInParagraph('cell-0-1-p', 0);
      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // Nothing merged, nothing escaped: both cells keep their text.
      expect(
        (document.getNodeById('cell-0-1-p') as ParagraphNode).text.toPlainText(),
        'C01',
      );
      expect(
        (document.getNodeById('cell-0-0-p1') as ParagraphNode).text.toPlainText(),
        'New Paragraph',
      );
      // The caret stayed put.
      final selection = testContext.composer.selection!;
      expect(selection.extent.nodeId, 'cell-0-1-p');
      expect(
        (selection.extent.nodePosition as TextNodePosition).offset,
        0,
      );
    });
  });

  group('table selection geometry (unit)', () {
    test('getSelectedChildrenBetween selects the rectangle without outer columns',
        () {
      // Aleksey's example: selecting [0,0] and [1,1] selects the 2x2 block,
      // WITHOUT the third column's cells.
      final document = _tableDoc();
      final table = document.getNodeById('table') as _TableNode;

      final selected = table.getSelectedChildrenBetween('cell-0-0', 'cell-1-1');

      expect(selected, ['cell-0-0', 'cell-0-1', 'cell-1-0', 'cell-1-1']);
    });

    test('getNodesInsideById filters a partial composite range via the selection hook',
        () {
      final document = _tableDoc();

      // The range cell-0-0-p0 .. cell-1-1-p covers the 2x2 block only: the
      // third column's leaves must NOT be included.
      final ids = document
          .getNodesInsideById('cell-0-0-p0', 'cell-1-1-p')
          .map((node) => node.id)
          .toList();

      expect(ids, [
        'cell-0-0-p0',
        'cell-0-0-p1',
        'cell-0-1-p',
        'cell-1-0-p',
        'cell-1-1-p',
      ]);
    });

    test('getNodesInsideById uses the natural children flow when the hook returns null',
        () {
      // A composite WITHOUT a getSelectedChildrenBetween override -> the
      // natural leaf flow between the anchors.
      final document = MutableDocument(nodes: [
        _NoFilterComposite(id: 'wrap', childrenList: [
          ParagraphNode(id: 'p1', text: AttributedText('One')),
          ParagraphNode(id: 'p2', text: AttributedText('Two')),
          ParagraphNode(id: 'p3', text: AttributedText('Three')),
        ]),
      ]);

      final ids = document.getNodesInsideById('p1', 'p3').map((n) => n.id).toList();

      expect(ids, ['p1', 'p2', 'p3']);
    });

    test('the CSV copyChildrenContent override flows through extractTextFromSelection',
        () {
      final document = _tableDoc();

      // Select the whole second row (single-paragraph cells -> clean CSV).
      final text = extractTextFromSelection(
        document: document,
        documentSelection: DocumentSelection(
          base: DocumentPosition(
            nodeId: 'cell-1-0-p',
            nodePosition: const TextNodePosition(offset: 0),
          ),
          extent: DocumentPosition(
            nodeId: 'cell-1-2-p',
            nodePosition: const TextNodePosition(offset: 3),
          ),
        ),
      );

      expect(text, '"C10","C11","C12"');
    });
  });

  group('table advanced behaviors', () {
    testWidgets('drag selection across cells snaps to the cell boundaries',
        (tester) async {
      final testContext = await _pumpTableEditor(tester);

      final layout = testContext.findEditContext().documentLayout;
      final from = DocumentPosition(
        nodeId: 'cell-0-0-p0',
        nodePosition: const TextNodePosition(offset: 5),
      );
      final to = DocumentPosition(
        nodeId: 'cell-0-1-p',
        nodePosition: const TextNodePosition(offset: 2),
      );
      final fromRect = layout.getRectForPosition(from)!;
      final toRect = layout.getRectForPosition(to)!;

      // Step-by-step drag WITH pumps between the moves: the robot's one-shot
      // helper doesn't pump between its moves, and the drag selection needs an
      // intermediate frame to resolve composite-child positions correctly.
      final gesture = await tester.startDocumentDragFromPosition(from: from);
      await tester.pump();
      await gesture.moveBy(toRect.center - fromRect.center);
      await tester.pump();
      await tester.endDocumentDragGesture(gesture);
      await tester.pump();

      // The adjust hooks snapped the anchors to the rectangle's cell edges.
      final selection = testContext.composer.selection!;
      expect(selection, isA<AdjustedDocumentSelection>());
      expect(
        selection.base,
        DocumentPosition(
          nodeId: 'cell-0-0-p0',
          nodePosition: const TextNodePosition(offset: 0),
        ),
      );
      expect(
        selection.extent,
        DocumentPosition(
          nodeId: 'cell-0-1-p',
          nodePosition: const TextNodePosition(offset: 3),
        ),
      );
    });

    testWidgets('arrow down from mid-paragraph keeps the table column (nearX)',
        (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Caret mid-text in column 1, row 0.
      await tester.placeCaretInParagraph('cell-0-1-p', 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      // CHARACTERIZATION: the nearX-aware getFirstChildInDirection keeps the
      // column — the caret lands in the same column, same offset, next row.
      final selection = testContext.composer.selection!;
      expect(selection.extent.nodeId, 'cell-1-1-p');
      expect(
        (selection.extent.nodePosition as TextNodePosition).offset,
        1,
      );
    });

    testWidgets('cell component States survive layout rebuilds (GlobalKey reuse)',
        (tester) async {
      final testContext = await _pumpTableEditor(tester);

      // Grab the six cell-component States BEFORE an edit.
      final statesBefore = List.generate(
        6,
        (i) => tester.state(find.byType(ColumnDocumentComponent).at(i)),
      );

      // Edit a cell paragraph — this rebuilds the layout.
      await tester.placeCaretInParagraph('cell-1-0-p', 0);
      await tester.typeKeyboardText('X');
      await tester.pump();

      // The States must be the SAME instances (the fork's DocumentLayout
      // reuses the children GlobalKeys across builds).
      final statesAfter = List.generate(
        6,
        (i) => tester.state(find.byType(ColumnDocumentComponent).at(i)),
      );
      for (var i = 0; i < 6; i += 1) {
        expect(statesAfter[i], same(statesBefore[i]),
            reason: 'cell component State #$i must survive the rebuild');
      }
    });

    testWidgets('shift+down at the last row exits the table, rounding the base '
        'to the row', (tester) async {
      final testContext = await _pumpTableEditor(tester,
          keyboardActions: [
        shiftPlusArrowToSelectCellsInsideOrGoOutside,
        shiftPlusArrowThroughTableToSelectByRow,
      ]);

      // Caret at the END of the last row's first cell.
      await tester.placeCaretInParagraph('cell-1-0-p', 3);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      // The selection extends below the table, with the base rounded to the
      // first cell of the base's row.
      final selection = testContext.composer.selection!;
      expect(selection, isA<AdjustedDocumentSelection>());
      expect(
        selection.base,
        DocumentPosition(
          nodeId: 'cell-1-0-p',
          nodePosition: const TextNodePosition(offset: 0),
        ),
      );
      expect(
        selection.extent,
        DocumentPosition(
          nodeId: 'footer',
          nodePosition: const TextNodePosition(offset: 6),
        ),
      );
    });

    testWidgets('shift+down from outside the table enters it rounded to the row',
        (tester) async {
      final testContext = await _pumpTableEditor(tester,
          keyboardActions: [
        shiftPlusArrowToSelectCellsInsideOrGoOutside,
        shiftPlusArrowThroughTableToSelectByRow,
      ]);

      // Caret in the paragraph BEFORE the table.
      await tester.placeCaretInParagraph('header', 0);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      // CHARACTERIZATION: the selection enters the table rounded to the first
      // row — the base stays in the header, the extent rounds to the LAST cell
      // of the row the base's affinity points at (row 0, column 2).
      final selection = testContext.composer.selection!;
      expect(selection.base.nodeId, 'header');
      expect(selection.extent.nodeId, 'cell-0-2-p');
      expect(
        (selection.extent.nodePosition as TextNodePosition).offset,
        3,
      );
    });
  });
}

/// Pumps the table editor with the standard test wiring.
Future<TestDocumentContext> _pumpTableEditor(
  WidgetTester tester, {
  List<SuperEditorKeyboardAction> keyboardActions = const [],
}) async {
  return tester
      .createDocument()
      .withCustomContent(_tableDoc())
      .withAddedComponents([_TableComponentBuilder()])
      .withAddedKeyboardActions(prepend: keyboardActions)
      .forDesktop()
      .withInputSource(TextInputSource.keyboard)
      .autoFocus(false)
      .pump();
}

/// Sets an expanded selection between two leaf positions.
void _selectRange(
  TestDocumentContext testContext, {
  required (String, int) from,
  required (String, int) to,
}) {
  testContext.editor.execute([
    ChangeSelectionRequest(
      DocumentSelection(
        base: DocumentPosition(
          nodeId: from.$1,
          nodePosition: TextNodePosition(offset: from.$2),
        ),
        extent: DocumentPosition(
          nodeId: to.$1,
          nodePosition: TextNodePosition(offset: to.$2),
        ),
      ),
      SelectionChangeType.placeCaret,
      SelectionReason.userInteraction,
    ),
  ]);
}

/// A composite WITHOUT the getSelectedChildrenBetween override (the natural
/// leaf flow applies inside getNodesInsideById).
class _NoFilterComposite extends CompositeNode {
  _NoFilterComposite({required super.id, required this.childrenList, super.metadata});

  @override
  final List<DocumentNode> childrenList;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _NoFilterComposite(id: id, childrenList: childrenList, metadata: {...metadata, ...newProperties});
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _NoFilterComposite(id: id, childrenList: childrenList, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _NoFilterComposite(id: id, childrenList: children, metadata: metadata);
  }
}

/// The table document: header, a 2x3 composite table (cell-0-0 has TWO
/// paragraphs for the placeholder test), footer — mirroring the demo.
MutableDocument _tableDoc() {
  return MutableDocument(nodes: [
    ParagraphNode(id: 'header', text: AttributedText('Table demo')),
    _TableNode(id: 'table', columnCount: 3, childrenList: [
      _TableCellNode(id: 'cell-0-0', childrenList: [
        ParagraphNode(id: 'cell-0-0-p0', text: AttributedText('First cell')),
        ParagraphNode(id: 'cell-0-0-p1', text: AttributedText('New Paragraph')),
      ]),
      _TableCellNode(id: 'cell-0-1', childrenList: [
        ParagraphNode(id: 'cell-0-1-p', text: AttributedText('C01')),
      ]),
      _TableCellNode(id: 'cell-0-2', childrenList: [
        ParagraphNode(id: 'cell-0-2-p', text: AttributedText('C02')),
      ]),
      _TableCellNode(id: 'cell-1-0', childrenList: [
        ParagraphNode(id: 'cell-1-0-p', text: AttributedText('C10')),
      ]),
      _TableCellNode(id: 'cell-1-1', childrenList: [
        ParagraphNode(id: 'cell-1-1-p', text: AttributedText('C11')),
      ]),
      _TableCellNode(id: 'cell-1-2', childrenList: [
        ParagraphNode(id: 'cell-1-2-p', text: AttributedText('C12')),
      ]),
    ]),
    ParagraphNode(id: 'footer', text: AttributedText('Footer')),
  ]);
}

/// Moves the caret to the next/previous cell in the table grid (Tab /
/// Shift+Tab). Replicates the demo's `tabToNextCell`.
ExecutionInstruction tabToNextCell({
  required SuperEditorContext editContext,
  required KeyEvent keyEvent,
}) {
  if (keyEvent is! KeyDownEvent && keyEvent is! KeyRepeatEvent) {
    return ExecutionInstruction.continueExecution;
  }
  if (keyEvent.logicalKey != LogicalKeyboardKey.tab) {
    return ExecutionInstruction.continueExecution;
  }
  final selection = editContext.composer.selection;
  if (selection == null || !selection.isCollapsed) {
    return ExecutionInstruction.continueExecution;
  }
  if (selection.extent.nodePosition is! TextNodePosition) {
    return ExecutionInstruction.continueExecution;
  }
  final resolved = _getTableAndCell(editContext, selection.extent.nodeId);
  if (resolved == null) {
    return ExecutionInstruction.continueExecution;
  }
  final (table, cell) = resolved;

  final direction = HardwareKeyboard.instance.isShiftPressed
      ? DocumentNodeLookupDirection.left
      : DocumentNodeLookupDirection.right;

  final tableComponent = editContext.documentLayout.getComponentByNodeId(table.id);
  if (tableComponent is! CompositeComponent) {
    return ExecutionInstruction.continueExecution;
  }
  final nextChild = tableComponent.getNextChildInDirection(cell.id, direction);
  if (nextChild == null) {
    return ExecutionInstruction.haltExecution;
  }
  final nextNode = editContext.document.getNodeById(nextChild.nodeId);
  if (nextNode == null) {
    return ExecutionInstruction.haltExecution;
  }

  editContext.editor.execute([
    ChangeSelectionRequest(
      DocumentSelection.collapsed(
        position: DocumentPosition(
          nodeId: nextNode.id,
          nodePosition: direction == DocumentNodeLookupDirection.left
              ? nextNode.endPosition
              : nextNode.beginningPosition,
        ).toLeafPosition(),
      ),
      SelectionChangeType.pushCaret,
      SelectionReason.userInteraction,
    ),
  ]);
  return ExecutionInstruction.haltExecution;
}

/// Shift+Arrow cell selection inside the table / going outside it (the demo's
/// `shiftPlusArrowToSelectCellsInsideOrGoOutside`, replicated). Cell jumps fire
/// when the text position is at the cell's edge (or the selection already spans
/// multiple cells); otherwise the default in-text extension runs.
ExecutionInstruction shiftPlusArrowToSelectCellsInsideOrGoOutside({
  required SuperEditorContext editContext,
  required KeyEvent keyEvent,
}) {
  if (keyEvent is! KeyDownEvent && keyEvent is! KeyRepeatEvent) {
    return ExecutionInstruction.continueExecution;
  }

  final arrows = {
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };
  if (!arrows.contains(keyEvent.logicalKey)) {
    return ExecutionInstruction.continueExecution;
  }
  var selection = editContext.composer.selection;
  if (selection == null) {
    return ExecutionInstruction.continueExecution;
  }
  if (selection is AdjustedDocumentSelection) {
    selection = selection.original;
  }
  if (!HardwareKeyboard.instance.isShiftPressed) {
    return ExecutionInstruction.continueExecution;
  }

  final resolvedBaseTable = _getTableAndCell(editContext, selection.base.nodeId);
  final resolvedExtentTable = _getTableAndCell(editContext, selection.extent.nodeId);
  if (resolvedBaseTable == null) {
    return ExecutionInstruction.continueExecution;
  }

  final (table, baseCell) = resolvedBaseTable;
  var multiCellSelection = true;

  _TableIndex extentIndex;
  DocumentComponent extentComponent;
  NodePosition extentPosition;
  if (resolvedExtentTable != null) {
    final (extentTable, extentCell) = resolvedExtentTable;
    multiCellSelection = baseCell.id != extentCell.id;
    extentIndex = table.getChildTableIndex(extentCell.id);
    extentComponent = editContext.documentLayout.getComponentByNodeId(extentCell.id)!;
    extentPosition = CompositeNodePosition.projectPositionIntoParent(
      extentCell.id,
      editContext.document.getNodePathById(selection.extent.nodeId)!,
      selection.extent.nodePosition,
    );
    if (extentTable.id != table.id) {
      return ExecutionInstruction.continueExecution;
    }
  } else {
    final isUpstream = editContext.document.getAffinityForSelection(selection) == TextAffinity.upstream;
    extentIndex = !isUpstream ? _TableIndex(0, table.rowsCount) : _TableIndex(0, -1);
    extentComponent = editContext.documentLayout.getComponentByNodeId(selection.extent.nodeId)!;
    extentPosition = selection.extent.nodePosition;
  }

  _TableIndex? nextCellIndex;
  DocumentNodeLookupDirection? goOutsideTableDirection;

  if (keyEvent.logicalKey == LogicalKeyboardKey.arrowRight &&
      (extentComponent.movePositionRight(extentPosition) == null || multiCellSelection)) {
    if (extentIndex.x + 1 < table.columnCount) {
      nextCellIndex = _TableIndex(extentIndex.x + 1, extentIndex.y);
    }
  }
  if (keyEvent.logicalKey == LogicalKeyboardKey.arrowLeft &&
      (extentComponent.movePositionLeft(extentPosition) == null || multiCellSelection)) {
    if (extentIndex.x - 1 >= 0) {
      nextCellIndex = _TableIndex(extentIndex.x - 1, extentIndex.y);
    }
  }
  if (keyEvent.logicalKey == LogicalKeyboardKey.arrowDown &&
      (extentComponent.movePositionDown(extentPosition) == null || multiCellSelection)) {
    if (extentIndex.y + 1 < table.rowsCount) {
      nextCellIndex = _TableIndex(extentIndex.x, extentIndex.y + 1);
    }
    goOutsideTableDirection = DocumentNodeLookupDirection.down;
  }
  if (keyEvent.logicalKey == LogicalKeyboardKey.arrowUp &&
      (extentComponent.movePositionUp(extentPosition) == null || multiCellSelection)) {
    if (extentIndex.y - 1 >= 0) {
      nextCellIndex = _TableIndex(extentIndex.x, extentIndex.y - 1);
    }
    goOutsideTableDirection = DocumentNodeLookupDirection.up;
  }

  if (resolvedExtentTable == null) {
    // extent is outside table
    if (goOutsideTableDirection != null) {
      final nextNode = editContext.document.getNextSelectableNode(
        startingNode: editContext.document.getNodeById(selection.extent.nodeId)!,
        documentLayoutResolver: () => editContext.documentLayout,
        direction: goOutsideTableDirection,
      );
      // and next node is also outside table - continue execution
      if (nextNode == null || !editContext.document.getNodePathById(nextNode.id)!.contains(table.id)) {
        return ExecutionInstruction.continueExecution;
      }
    } else {
      // and user pressed left or right - continue
      return ExecutionInstruction.continueExecution;
    }
  }

  // Select multiple cells inside Table
  if (nextCellIndex != null) {
    final nextCell = table.getChildAtIndex(nextCellIndex);

    final adjustedCells = table.getSelectedChildrenBetween(baseCell.id, nextCell.id);
    final firstCell = table.getChildByNodeId(adjustedCells!.first)!;
    final lastCell = table.getChildByNodeId(adjustedCells.last)!;

    final newSelection = DocumentSelection(
      base: DocumentPosition(
        nodeId: baseCell.id,
        nodePosition: baseCell.beginningPosition,
      ).toLeafPosition(),
      extent: DocumentPosition(
        nodeId: nextCell.id,
        nodePosition: nextCell.endPosition,
      ).toLeafPosition(),
    );

    final adjusted = AdjustedDocumentSelection(
      base: DocumentPosition(
        nodeId: firstCell.id,
        nodePosition: firstCell.beginningPosition,
      ).toLeafPosition(),
      extent: DocumentPosition(
        nodeId: lastCell.id,
        nodePosition: lastCell.endPosition,
      ).toLeafPosition(),
      original: newSelection,
    );

    editContext.editor.execute([
      ChangeSelectionRequest(
        adjusted,
        SelectionChangeType.pushCaret,
        SelectionReason.userInteraction,
      ),
    ]);
    return ExecutionInstruction.haltExecution;
  }

  // Next cell is out of bounds, so let's go outside table
  if (goOutsideTableDirection != null && resolvedExtentTable != null) {
    final goDown = goOutsideTableDirection == DocumentNodeLookupDirection.down;
    final nextNode = editContext.document.getNextSelectableNode(
      startingNode: table,
      documentLayoutResolver: () => editContext.documentLayout,
      direction: goOutsideTableDirection,
    );
    if (nextNode != null) {
      final newSelection = DocumentSelection(
        base: DocumentPosition(
          nodeId: baseCell.id,
          nodePosition: baseCell.beginningPosition,
        ).toLeafPosition(),
        extent: DocumentPosition(
          nodeId: nextNode.id,
          nodePosition: goDown ? nextNode.endPosition : nextNode.beginningPosition,
        ).toLeafPosition(),
      );
      final baseCellIndex = table.getChildTableIndex(baseCell.id);
      final firstCellIndex = _TableIndex(goDown ? 0 : table.columnCount - 1, baseCellIndex.y);
      final firstCell = table.getChildAtIndex(firstCellIndex);
      final adjusted = AdjustedDocumentSelection(
        base: DocumentPosition(
          nodeId: firstCell.id,
          nodePosition: goDown ? firstCell.beginningPosition : firstCell.endPosition,
        ).toLeafPosition(),
        extent: newSelection.extent,
        original: newSelection,
      );
      editContext.editor.execute([
        ChangeSelectionRequest(
          adjusted,
          SelectionChangeType.pushCaret,
          SelectionReason.userInteraction,
        ),
      ]);
    }
    return ExecutionInstruction.haltExecution;
  }

  // Multiple cells selected inside table, and there is nowhere to go (for
  // example when user presses left on the first column) - halt execution so
  // the in-cell selection isn't corrupted.
  if (multiCellSelection) {
    return ExecutionInstruction.haltExecution;
  }

  return ExecutionInstruction.continueExecution;
}

/// Row-rounding selection when the base sits outside the table (the demo's
/// `shiftPlusArrowThroughTableToSelectByRow`, replicated): shift+up/down from
/// outside rounds the extent to the row's first/last cell inside the table.
ExecutionInstruction shiftPlusArrowThroughTableToSelectByRow({
  required SuperEditorContext editContext,
  required KeyEvent keyEvent,
}) {
  if (keyEvent is! KeyDownEvent && keyEvent is! KeyRepeatEvent) {
    return ExecutionInstruction.continueExecution;
  }

  final arrows = {
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };
  if (!arrows.contains(keyEvent.logicalKey)) {
    return ExecutionInstruction.continueExecution;
  }
  var selection = editContext.composer.selection;
  if (selection == null) {
    return ExecutionInstruction.continueExecution;
  }
  if (selection is AdjustedDocumentSelection) {
    selection = selection.original;
  }
  if (!HardwareKeyboard.instance.isShiftPressed) {
    return ExecutionInstruction.continueExecution;
  }

  final resolvedBaseTable = _getTableAndCell(editContext, selection.base.nodeId);
  final resolvedExtentTable = _getTableAndCell(editContext, selection.extent.nodeId);

  if (resolvedBaseTable != null) {
    // we are inside table - continue
    return ExecutionInstruction.continueExecution;
  }

  final baseNode = editContext.document.getNodeById(selection.base.nodeId)!;
  final extentNode = editContext.document.getNodeById(selection.extent.nodeId)!;
  final extentComponent = editContext.documentLayout.getComponentByNodeId(selection.extent.nodeId)!;

  final extentTable = resolvedExtentTable;
  final selectionThroughTable = extentTable != null;

  if ({LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.arrowRight}.contains(keyEvent.logicalKey)) {
    if (selectionThroughTable) {
      return ExecutionInstruction.haltExecution;
    }
    return ExecutionInstruction.continueExecution;
  }

  // Arrow down, but can go within leaf node (and no selection between table
  // and non table).
  if (keyEvent.logicalKey == LogicalKeyboardKey.arrowDown &&
      (extentComponent.movePositionDown(selection.extent.nodePosition) != null) &&
      !selectionThroughTable) {
    return ExecutionInstruction.continueExecution;
  }

  // Arrow up, but can go within leaf node (and no selection between table and
  // non table).
  if (keyEvent.logicalKey == LogicalKeyboardKey.arrowUp &&
      (extentComponent.movePositionUp(selection.extent.nodePosition) != null) &&
      !selectionThroughTable) {
    return ExecutionInstruction.continueExecution;
  }

  final goUp = keyEvent.logicalKey == LogicalKeyboardKey.arrowUp;

  DocumentNode? newExtentNode;
  bool? isUpstream;

  if (extentTable != null) {
    // When selection starts before or after table and ends inside table, then
    // user presses shift+arrow.
    final (table, extentCell) = extentTable;
    isUpstream = editContext.document.getAffinityBetweenNodes(baseNode, extentCell) != TextAffinity.downstream;

    final cellIndex = table.getChildTableIndex(extentCell.id);
    final nextCellIndex = _TableIndex(
      isUpstream ? 0 : table.columnCount - 1,
      cellIndex.y + (goUp ? -1 : 1),
    );

    if (nextCellIndex.y >= table.rowsCount || nextCellIndex.y < 0) {
      newExtentNode = editContext.document.getNextSelectableNode(
        startingNode: table,
        documentLayoutResolver: () => editContext.documentLayout,
        direction: goUp ? DocumentNodeLookupDirection.up : DocumentNodeLookupDirection.down,
      );
    } else {
      if (resolvedBaseTable == null) {
        newExtentNode = table.getChildAtIndex(nextCellIndex);
      }
    }
    if (newExtentNode == null) {
      // The extent is inside table
      return ExecutionInstruction.haltExecution;
    }
  } else {
    final nodeAfterExtent = editContext.document.getNextSelectableNode(
      startingNode: extentNode,
      documentLayoutResolver: () => editContext.documentLayout,
      direction: goUp ? DocumentNodeLookupDirection.up : DocumentNodeLookupDirection.down,
    );
    if (nodeAfterExtent != null) {
      isUpstream = editContext.document.getAffinityBetweenNodes(baseNode, nodeAfterExtent) != TextAffinity.downstream;
      final nodeAfterExtentTable = _getTableAndCell(editContext, nodeAfterExtent.id);
      if (nodeAfterExtentTable != null && resolvedBaseTable == null) {
        final (table, cell) = nodeAfterExtentTable;
        final cellIndex = table.getChildTableIndex(cell.id);
        final nextCellIndex = _TableIndex(isUpstream ? 0 : table.columnCount - 1, cellIndex.y);
        newExtentNode = table.getChildAtIndex(nextCellIndex);
      }
    }
  }

  if (newExtentNode != null) {
    final nextExtent = DocumentPosition(
      nodeId: newExtentNode.id,
      nodePosition: isUpstream! ? newExtentNode.beginningPosition : newExtentNode.endPosition,
    ).toLeafPosition();
    editContext.editor.execute([
      ChangeSelectionRequest(
        DocumentSelection(base: selection.base, extent: nextExtent),
        SelectionChangeType.pushCaret,
        SelectionReason.userInteraction,
      ),
    ]);
    return ExecutionInstruction.haltExecution;
  }

  return ExecutionInstruction.continueExecution;
}

/// Resolves the (table, cell) pair enclosing a leaf node.
(_TableNode, _TableCellNode)? _getTableAndCell(
  SuperEditorContext editContext,
  String leafNodeId,
) {
  final path = editContext.document.getNodePathById(leafNodeId);
  if (path == null || path.length < 3) {
    return null;
  }
  final table = editContext.document.getNodeById(path[0]);
  final cell = editContext.document.getNodeById(path[1]);
  if (table is! _TableNode || cell is! _TableCellNode) {
    return null;
  }
  return (table, cell);
}

/// The demo's table node: a flat cell list + column count, rectangular
/// cell-range selection, and whole-table removal when every cell emptied.
class _TableNode extends CompositeNode {
  _TableNode({
    required super.id,
    required this.childrenList,
    required this.columnCount,
    super.metadata,
  });

  @override
  final List<DocumentNode> childrenList;

  final int columnCount;

  int get rowsCount =>
      children.isEmpty ? 0 : (children.length + columnCount - 1) ~/ columnCount;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  NodeSelection computeSelection({required NodePosition base, required NodePosition extent}) {
    assert(base is CompositeNodePosition);
    assert(extent is CompositeNodePosition);
    return CompositeNodeSelection(
      base: base as CompositeNodePosition,
      extent: extent as CompositeNodePosition,
    );
  }

  @override
  List<String>? getSelectedChildrenBetween(String upstreamChildId, String downstreamChildId) {
    final baseIndex = getChildIndexByNodeId(upstreamChildId);
    final extentIndex = getChildIndexByNodeId(downstreamChildId);
    if (baseIndex == -1 || extentIndex == -1) {
      return null;
    }

    final minX = min(baseIndex, extentIndex) % columnCount;
    final maxX = max(baseIndex, extentIndex) % columnCount;
    final minY = min(baseIndex, extentIndex) ~/ columnCount;
    final maxY = max(baseIndex, extentIndex) ~/ columnCount;

    final selected = <String>[];
    for (var y = minY; y <= maxY; y += 1) {
      for (var x = 0; x < columnCount; x += 1) {
        if (x < minX || x > maxX) {
          continue;
        }
        final index = y * columnCount + x;
        if (index < children.length) {
          selected.add(getChildAt(index).id);
        }
      }
    }
    return selected;
  }

  // The demo's cell-level selection adjustments (replicated): when a selection
  // spans different cells, snap the anchors to the rectangle's first/last cell
  // edges; when it starts (or ends) inside the table and goes outside, round to
  // the row's edges. Tests run on desktop -> the demo's `useCellBasedSelection`
  // is effectively true here.
  @override
  CompositeNodePosition? adjustUpstreamPosition({
    required CompositeNodePosition upstreamPosition,
    CompositeNodePosition? downstreamPosition,
  }) {
    // When both positions within the table, but different cells.
    if (downstreamPosition != null && downstreamPosition.childNodeId != upstreamPosition.childNodeId) {
      final selection = getSelectedChildrenBetween(upstreamPosition.childNodeId, downstreamPosition.childNodeId);
      if (selection == null || selection.isEmpty) {
        return null;
      }
      final firstChild = getChildByNodeId(selection.first)!;
      return CompositeNodePosition(firstChild.id, firstChild.beginningPosition);
    }

    if (downstreamPosition == null) {
      // When selection starts in the table, but goes outside - start it with
      // the beginning of the row.
      final tableIndex = getChildTableIndex(upstreamPosition.childNodeId);
      final child = getChildAtIndex(_TableIndex(0, tableIndex.y));
      return CompositeNodePosition(child.id, child.beginningPosition);
    }

    return null;
  }

  @override
  CompositeNodePosition? adjustDownstreamPosition({
    required CompositeNodePosition downstreamPosition,
    CompositeNodePosition? upstreamPosition,
  }) {
    // When both positions within the table, but different cells.
    if (upstreamPosition != null && downstreamPosition.childNodeId != upstreamPosition.childNodeId) {
      final selection = getSelectedChildrenBetween(upstreamPosition.childNodeId, downstreamPosition.childNodeId);
      if (selection == null || selection.isEmpty) {
        return null;
      }
      final lastChild = getChildByNodeId(selection.last)!;
      return CompositeNodePosition(lastChild.id, lastChild.endPosition);
    }

    if (upstreamPosition == null) {
      // When selection starts outside the table, but ends in the table - round
      // to the last node of the row.
      final tableIndex = getChildTableIndex(downstreamPosition.childNodeId);
      final child = getChildAtIndex(_TableIndex(columnCount - 1, tableIndex.y));
      return CompositeNodePosition(child.id, child.endPosition);
    }

    return null;
  }

  /// The demo's CSV copy (replicated): rows separated by newlines, cells
  /// quoted and comma-separated.
  @override
  String? copyChildrenContent(List<CompositeNodeChildTextContent> content) {
    final result = StringBuffer();
    int? currentRow;
    var afterNewline = true;
    for (final child in content) {
      final index = getChildTableIndex(child.childNodeId);
      if (currentRow != null && currentRow != index.y) {
        result.writeln();
        afterNewline = true;
      }
      if (!afterNewline) {
        result.write(',');
      }
      result.write('"${child.text}"');
      currentRow = index.y;
      afterNewline = false;
    }
    return result.toString();
  }

  _TableIndex getChildTableIndex(String childId) {
    final index = childrenList.indexWhere((c) => c.id == childId);
    if (index == -1) {
      throw Exception('Unable to find child by id $childId');
    }
    return _TableIndex.fromListIndex(index, columnCount);
  }

  DocumentNode getChildAtIndex(_TableIndex index) {
    final listIndex = index.y * columnCount + index.x;
    if (listIndex < 0 || listIndex >= childrenList.length) {
      throw Exception('Unable to find child for cell at index [${index.x}, ${index.y}]');
    }
    return childrenList[listIndex];
  }

  @override
  CompositeNode? resolveWhenChildrenAffected({
    required List<String> removedChildIds,
    required List<String> emptiedChildIds,
    required bool selectionFlowedThrough,
  }) {
    if (emptiedChildIds.length == children.length) {
      // When the whole table is selected and delete is pressed - delete it
      // completely (the demo's behavior).
      return null;
    }
    return this;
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

  _TableNode _copyWith({
    required List<DocumentNode> children,
    Map<String, dynamic>? metadata,
  }) {
    return _TableNode(
      id: id,
      childrenList: children,
      columnCount: columnCount,
      metadata: metadata ?? this.metadata,
    );
  }
}

/// The demo's cell node: isolating, and it re-inserts a placeholder paragraph
/// when its children were all deleted.
class _TableCellNode extends CompositeNode {
  _TableCellNode({required super.id, required this.childrenList, super.metadata});

  @override
  final List<DocumentNode> childrenList;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  bool get isIsolating => true;

  @override
  CompositeNode? resolveWhenChildrenAffected({
    required List<String> removedChildIds,
    required List<String> emptiedChildIds,
    required bool selectionFlowedThrough,
  }) {
    if (children.isEmpty) {
      return copyWithChildren([
        ParagraphNode(id: removedChildIds.last, text: AttributedText()),
      ]);
    }
    return this;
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

  _TableCellNode _copyWith({
    required List<DocumentNode> children,
    Map<String, dynamic>? metadata,
  }) {
    return _TableCellNode(id: id, childrenList: children, metadata: metadata ?? this.metadata);
  }
}

class _TableViewModel extends CompositeNodeViewModel {
  _TableViewModel({
    required super.nodeId,
    required super.children,
    this.columnCount = 1,
  });

  final int columnCount;

  @override
  SingleColumnLayoutComponentViewModel copy() {
    return internalCopy(
      _TableViewModel(nodeId: nodeId, children: children, columnCount: columnCount),
    );
  }
}

class _TableCellViewModel extends CompositeNodeViewModel {
  _TableCellViewModel({required super.nodeId, required super.children});

  @override
  SingleColumnLayoutComponentViewModel copy() {
    return internalCopy(_TableCellViewModel(nodeId: nodeId, children: children));
  }
}

class _TableComponentBuilder implements ComponentBuilder {
  @override
  SingleColumnLayoutComponentViewModel? createViewModel(
    PresenterContext presenterContext,
    Document document,
    DocumentNode node,
  ) {
    if (node is _TableCellNode) {
      return _TableCellViewModel(
        nodeId: node.id,
        children: node.children.map((child) => presenterContext.createViewModel(child)!).toList(),
      );
    } else if (node is _TableNode) {
      return _TableViewModel(
        nodeId: node.id,
        children: node.children.map((child) => presenterContext.createViewModel(child)!).toList(),
        columnCount: node.columnCount,
      );
    }
    return null;
  }

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext componentContext,
    SingleColumnLayoutComponentViewModel componentViewModel,
  ) {
    if (componentViewModel is _TableViewModel) {
      return _TableComponent(
        key: componentContext.componentKey,
        columnCount: componentViewModel.columnCount,
        children: _buildChildren(componentContext, componentViewModel.children),
      );
    }
    if (componentViewModel is _TableCellViewModel) {
      return ColumnDocumentComponent(
        key: componentContext.componentKey,
        children: _buildChildren(componentContext, componentViewModel.children),
      );
    }
    return null;
  }

  List<CompositeComponentChild> _buildChildren(
    SingleColumnDocumentComponentContext componentContext,
    List<SingleColumnLayoutComponentViewModel> children,
  ) {
    return children.map((childViewModel) {
      final (componentKey, component) = componentContext.buildChildComponent(childViewModel);
      return CompositeComponentChild(
        nodeId: childViewModel.nodeId,
        componentKey: componentKey,
        widget: component,
      );
    }).toList();
  }
}

/// The demo's table component: a grid of cell components with directional
/// navigation across the grid.
class _TableComponent extends StatefulWidget {
  const _TableComponent({
    super.key,
    required this.children,
    required this.columnCount,
  });

  final List<CompositeComponentChild> children;
  final int columnCount;

  @override
  State<_TableComponent> createState() => _TableComponentState();
}

class _TableComponentState extends State<_TableComponent>
    with CompositeComponent<_TableComponent> {
  int get _rowsCount =>
      widget.children.isEmpty ? 0 : (widget.children.length + widget.columnCount - 1) ~/ widget.columnCount;

  @override
  List<CompositeComponentChild> getChildren() => widget.children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var y = 0; y < _rowsCount; y += 1) {
      final rowChildren = <Widget>[];
      for (var x = 0; x < widget.columnCount; x += 1) {
        final index = y * widget.columnCount + x;
        if (index < widget.children.length) {
          rowChildren.add(Expanded(child: widget.children[index].widget));
        }
      }
      rows.add(Row(
        // Table cells align at the TOP (a centered alignment would offset the
        // single-paragraph cells against taller ones and break position-based
        // gestures in tests).
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rowChildren,
      ));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  @override
  CompositeComponentChild? getNextChildInDirection(
    String sinceChildId,
    DocumentNodeLookupDirection direction,
  ) {
    final children = getChildren();
    final index = children.indexWhere((c) => c.nodeId == sinceChildId);
    if (index == -1) {
      return null;
    }

    final x = index % widget.columnCount;
    final y = index ~/ widget.columnCount;

    var nextX = x;
    var nextY = y;
    switch (direction) {
      case DocumentNodeLookupDirection.up:
        nextY = y - 1;
      case DocumentNodeLookupDirection.down:
        nextY = y + 1;
      case DocumentNodeLookupDirection.left:
        if (x > 0) {
          nextX = x - 1;
        } else {
          nextX = widget.columnCount - 1;
          nextY = y - 1;
        }
      case DocumentNodeLookupDirection.right:
        if (x < widget.columnCount - 1) {
          nextX = x + 1;
        } else {
          nextX = 0;
          nextY = y + 1;
        }
    }

    if (nextY < 0 || nextY >= _rowsCount) {
      return null;
    }
    final nextIndex = nextY * widget.columnCount + nextX;
    if (nextIndex < 0 || nextIndex >= children.length) {
      return null;
    }
    return children[nextIndex];
  }

  /// The demo's column-aware first-child lookup (replicated): up/down target
  /// the column under [nearX] (the first row's cell geometry), left/right the
  /// grid edges.
  @override
  CompositeComponentChild getFirstChildInDirection(
    DocumentNodeLookupDirection direction, {
    double? nearX,
  }) {
    _TableIndex index;
    if (direction == DocumentNodeLookupDirection.up ||
        direction == DocumentNodeLookupDirection.down) {
      final targetColumn = nearX != null ? getColumnIndexForX(nearX) : 0;
      if (direction == DocumentNodeLookupDirection.up) {
        index = _TableIndex(targetColumn, _rowsCount - 1);
      } else {
        index = _TableIndex(targetColumn, 0);
      }
    } else {
      if (direction == DocumentNodeLookupDirection.left) {
        index = _TableIndex(widget.columnCount - 1, _rowsCount - 1);
      } else {
        index = _TableIndex(0, 0);
      }
    }
    return getChildren()[index.toListIndex(widget.columnCount)];
  }

  /// The column whose cell contains the horizontal offset [x] (measured
  /// against the first row's cells), or 0 when it can't be determined.
  int getColumnIndexForX(double x) {
    final selfRender = context.findRenderObject();
    if (selfRender is! RenderBox || getChildren().isEmpty) {
      return 0;
    }
    final firstRow = getChildren()
        .take(widget.columnCount)
        .map((child) {
          final renderObject = child.componentKey.currentState?.context.findRenderObject();
          return renderObject is RenderBox ? renderObject : null;
        })
        .toList();
    var accumulated = 0.0;
    for (var column = 0; column < firstRow.length; column += 1) {
      final renderObject = firstRow[column];
      if (renderObject == null) {
        continue;
      }
      accumulated += renderObject.size.width;
      if (accumulated > x) {
        return column;
      }
    }
    return 0;
  }

  @override
  CompositeComponentChild getChildForOffset(Offset componentOffset) {
    final selfRender = context.findRenderObject();
    if (selfRender is RenderBox) {
      for (final child in getChildren()) {
        final renderObject = child.componentKey.currentState?.context.findRenderObject();
        if (renderObject is RenderBox) {
          final globalTopLeft = renderObject.localToGlobal(Offset.zero);
          final localTopLeft = selfRender.globalToLocal(globalTopLeft);
          final rect = Rect.fromLTWH(
            localTopLeft.dx,
            localTopLeft.dy,
            renderObject.size.width,
            renderObject.size.height,
          );
          if (rect.contains(componentOffset)) {
            return child;
          }
        }
      }
    }
    // Outside the grid: above -> first child, below -> last child.
    return componentOffset.dy < 0 ? getChildren().first : getChildren().last;
  }
}

/// A (column, row) grid coordinate for the table cells.
class _TableIndex {
  final int x;
  final int y;

  _TableIndex(this.x, this.y);

  factory _TableIndex.fromListIndex(int index, int columnCount) {
    final y = (index / columnCount).floor();
    final x = index % columnCount;
    return _TableIndex(x, y);
  }

  int toListIndex(int columnCount) {
    return y * columnCount + x;
  }

  @override
  String toString() => 'TableIndex[$x, $y]';
}
