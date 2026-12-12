import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_test_robots/flutter_test_robots.dart';
import 'package:super_editor/super_editor.dart';
import 'package:super_editor/super_editor_test.dart';

/// Behavior tests for the components-in-components demo mechanics
/// (example/lib/main_components_in_components.dart): nested composite banners
/// render, and normal editing (caret placement, typing, deletion) works
/// INSIDE nested composite content.
///
/// The demo's screen types are file-private, so the tests replicate the demo's
/// mechanics with test-local types: a `_BannerNode` composite (default
/// CompositeNode behavior + blockType metadata) rendered through a
/// ProxyDocumentComponent-wrapped column, exactly like the demo's banner.
void main() {
  group('SuperEditor composite banner', () {
    testWidgets('renders nested banner content', (tester) async {
      await tester //
          .createDocument()
          .withCustomContent(_bannerDoc())
          .withAddedComponents([_BannerComponentBuilder()])
          .autoFocus(false)
          .pump();

      // The top-level, banner, and nested-banner content all render — the
      // components of the NESTED paragraphs resolve through the composites.
      expect(
        SuperEditorInspector.findTextInComponent('header').toPlainText(),
        'Main header',
      );
      expect(
        SuperEditorInspector.findTextInComponent('banner-header').toPlainText(),
        'Hello, Banner!',
      );
      expect(
        SuperEditorInspector.findTextInComponent('inner-header').toPlainText(),
        'Info!',
      );
      expect(
        SuperEditorInspector.findTextInComponent('inner-description').toPlainText(),
        'Internal banner text.',
      );
      expect(
        SuperEditorInspector.findTextInComponent('footer').toPlainText(),
        'Footer',
      );
    });

    testWidgets('places the caret and types inside a nested banner paragraph',
        (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_bannerDoc())
          .withAddedComponents([_BannerComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // Place the caret inside the NESTED banner's paragraph and type.
      await tester.placeCaretInParagraph('inner-description', 0);
      await tester.typeKeyboardText('X');

      final document = testContext.findEditContext().document;
      final paragraph = document.getNodeById('inner-description') as ParagraphNode;
      expect(paragraph.text.toPlainText(), 'XInternal banner text.');
    });

    testWidgets('deletes a selection spanning nested paragraphs, keeping the banner',
        (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_bannerDoc())
          .withAddedComponents([_BannerComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // Focus the editor first, then select across the two paragraphs of the
      // NESTED banner.
      await tester.placeCaretInParagraph('footer', 0);
      testContext.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(
            base: DocumentPosition(
              nodeId: 'inner-header',
              nodePosition: const TextNodePosition(offset: 0),
            ),
            extent: DocumentPosition(
              nodeId: 'inner-description',
              nodePosition: const TextNodePosition(offset: 4),
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
      await tester.pump();

      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // The selected text is gone. The two nested paragraphs merge into one
      // (same non-isolating parent), so the banner's content collapses to the
      // surviving remainder.
      final innerBanner = document.getNodeById('inner-banner');
      expect(innerBanner, isA<_BannerNode>());
      final innerText = (innerBanner as _BannerNode)
          .children
          .map((child) => (child as ParagraphNode).text.toPlainText())
          .join();
      expect(innerText, 'rnal banner text.');
    });

    testWidgets('emptying a nested paragraph keeps the banner structure',
        (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_bannerDoc())
          .withAddedComponents([_BannerComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // Focus the editor first, then select the whole nested-banner
      // description and delete it.
      await tester.placeCaretInParagraph('footer', 0);
      testContext.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(
            base: DocumentPosition(
              nodeId: 'inner-description',
              nodePosition: const TextNodePosition(offset: 0),
            ),
            extent: DocumentPosition(
              nodeId: 'inner-description',
              nodePosition: const TextNodePosition(offset: 21),
            ),
          ),
          SelectionChangeType.placeCaret,
          SelectionReason.userInteraction,
        ),
      ]);
      await tester.pump();

      await tester.pressBackspace();

      final document = testContext.findEditContext().document;
      // The paragraph is empty but the nested banner keeps its children
      // (the default CompositeNode resolution only removes EMPTY composites).
      expect(
        (document.getNodeById('inner-description') as ParagraphNode).text.toPlainText(),
        '',
      );
      final innerBanner = document.getNodeById('inner-banner');
      expect(innerBanner, isA<_BannerNode>());
      expect((innerBanner as _BannerNode).children.length, 2);
    });

    testWidgets('a selection running through the banner from before to after it '
        'REMOVES the banner (self-deletion when empty)', (tester) async {
      final testContext = await tester //
          .createDocument()
          .withCustomContent(_bannerDoc())
          .withAddedComponents([_BannerComponentBuilder()])
          .forDesktop()
          .withInputSource(TextInputSource.keyboard)
          .autoFocus(false)
          .pump();

      // Select from mid-header to mid-footer: PARTIAL endpoints (no caret
      // reinsertion lands inside the banner), every banner child gets deleted,
      // and the default CompositeNode resolution removes the emptied banners
      // (the banner demo's "deletes itself once content is empty" behavior).
      await tester.placeCaretInParagraph('footer', 0);
      testContext.editor.execute([
        ChangeSelectionRequest(
          DocumentSelection(
            base: DocumentPosition(
              nodeId: 'header',
              nodePosition: const TextNodePosition(offset: 5),
            ),
            extent: DocumentPosition(
              nodeId: 'footer',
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
      // Both banners are GONE (each emptied and self-removed).
      expect(document.getNodeById('main-banner'), isNull);
      expect(document.getNodeById('inner-banner'), isNull);
      // The endpoint paragraphs merged (standard full-range deletion): the
      // header keeps its residual text and absorbs the footer's remainder.
      expect(
        (document.getNodeById('header') as ParagraphNode).text.toPlainText(),
        'Main ter',
      );
      expect(document.getNodeById('footer'), isNull);
    });
  });
}

/// The banner document: header, main banner (with a nested info banner and a
/// trailing paragraph), footer — mirroring the demo's structure.
MutableDocument _bannerDoc() {
  return MutableDocument(nodes: [
    ParagraphNode(id: 'header', text: AttributedText('Main header')),
    _BannerNode(id: 'main-banner', childrenList: [
      ParagraphNode(id: 'banner-header', text: AttributedText('Hello, Banner!')),
      _BannerNode(id: 'inner-banner', childrenList: [
        ParagraphNode(id: 'inner-header', text: AttributedText('Info!')),
        ParagraphNode(id: 'inner-description', text: AttributedText('Internal banner text.')),
      ]),
      ParagraphNode(id: 'banner-trailing', text: AttributedText('Banner trailing.')),
    ]),
    ParagraphNode(id: 'footer', text: AttributedText('Footer')),
  ]);
}

const _bannerBlockType = NamedAttribution('banner');

/// The demo's banner node: a [CompositeNode] with default behavior and a
/// `banner` blockType metadata (the demos' style selectors key off it).
class _BannerNode extends CompositeNode {
  _BannerNode({
    required super.id,
    required this.childrenList,
    Map<String, dynamic>? metadata,
  }) : super(
          metadata: {
            if (metadata != null) ...metadata,
            NodeMetadata.blockType: _bannerBlockType,
          },
        );

  final List<DocumentNode> childrenList;

  @override
  Iterable<DocumentNode> get children => childrenList;

  @override
  DocumentNode copyWithAddedMetadata(Map<String, dynamic> newProperties) {
    return _BannerNode(
      id: id,
      childrenList: childrenList,
      metadata: {...?metadata, ...newProperties},
    );
  }

  @override
  DocumentNode copyAndReplaceMetadata(Map<String, dynamic> newMetadata) {
    return _BannerNode(id: id, childrenList: childrenList, metadata: newMetadata);
  }

  @override
  CompositeNode copyWithChildren(List<DocumentNode> children) {
    return _BannerNode(id: id, childrenList: children, metadata: metadata);
  }
}

class _BannerViewModel extends CompositeNodeViewModel {
  _BannerViewModel({required super.nodeId, required super.children});

  @override
  SingleColumnLayoutComponentViewModel copy() {
    return internalCopy(_BannerViewModel(nodeId: nodeId, children: children));
  }
}

class _BannerComponentBuilder implements ComponentBuilder {
  @override
  SingleColumnLayoutComponentViewModel? createViewModel(
    PresenterContext presenterContext,
    Document document,
    DocumentNode node,
  ) {
    if (node is! _BannerNode) {
      return null;
    }
    return _BannerViewModel(
      nodeId: node.id,
      children: node.children.map((child) => presenterContext.createViewModel(child)!).toList(),
    );
  }

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext componentContext,
    SingleColumnLayoutComponentViewModel componentViewModel,
  ) {
    if (componentViewModel is! _BannerViewModel) {
      return null;
    }
    return _BannerComponent(
      key: componentContext.componentKey,
      children: componentViewModel.children.map((childViewModel) {
        final (componentKey, component) = componentContext.buildChildComponent(childViewModel);
        return CompositeComponentChild(
          nodeId: childViewModel.nodeId,
          componentKey: componentKey,
          widget: component,
        );
      }).toList(),
    );
  }
}

class _BannerComponent extends StatefulWidget {
  const _BannerComponent({super.key, required this.children});

  final List<CompositeComponentChild> children;

  @override
  State<_BannerComponent> createState() => _BannerComponentState();
}

class _BannerComponentState extends State<_BannerComponent>
    with ProxyDocumentComponent<_BannerComponent> {
  @override
  final childDocumentComponentKey = GlobalKey(debugLabel: 'banner-internal-column');

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.blue,
          borderRadius: BorderRadius.circular(8),
        ),
        child: ColumnDocumentComponent(
          key: childDocumentComponentKey,
          children: widget.children,
        ),
      ),
    );
  }
}
