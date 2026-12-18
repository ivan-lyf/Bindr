import SwiftUI
import BindrCore

/// Everything in the popover. Navigation is a simple stack of routes with a back button,
/// which works reliably inside an `NSPopover`.
struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let error = model.setupError {
                    ContentUnavailableView {
                        Label("Can't open your library", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Quit Bindr") { NSApp.terminate(nil) }
                    }
                } else if let drop = model.pendingDrop {
                    AddToView(drop: drop)
                } else if !model.onboarded {
                    OnboardingView()
                } else {
                    screen(for: model.route.last)
                        .id(model.route.last)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if let toast = model.toast {
                ToastView(text: toast)
                    .onTapGesture { model.toast = nil }
            }
        }
        .frame(width: AppModel.popoverSize.width, height: AppModel.popoverSize.height)
        .popoverBackground()
        .animation(.snappy(duration: 0.2), value: model.route)
        .animation(.snappy(duration: 0.2), value: model.toast)
        .onExitCommand { model.route.isEmpty ? model.closePopover() : model.pop() }
        .background {
            // ⌘Z takes back Bindr's last change. Disabled when there is none, so text fields keep their own undo.
            Button("Undo") { model.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(model.undoStep == nil)
                .hidden()
        }
    }

    @ViewBuilder
    func screen(for route: Route?) -> some View {
        switch route {
        case nil: HomeView()
        case .course(let slug): CourseView(slug: slug)
        case .newCourse: CourseEditor(existing: nil)
        case .editCourse(let slug): CourseEditor(existing: model.card(slug)?.course)
        case .connect: ConnectView()
        case .history(let material): HistoryView(material: material)
        }
    }
}
