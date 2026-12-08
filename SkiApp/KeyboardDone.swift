import SwiftUI
import UIKit

extension View {
    func doneOnSubmit() -> some View {
        submitLabel(.done)
            .onSubmit {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
    }

    func keyboardDoneToolbar(focus: FocusState<Bool>.Binding) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focus.wrappedValue {
                    Spacer()
                    Button("Done") { focus.wrappedValue = false }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.blue)
                }
            }
        }
    }

    func keyboardDoneToolbar() -> some View {
        modifier(KeyboardDoneField())
    }
}

private struct KeyboardDoneField: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .keyboardDoneToolbar(focus: $focused)
    }
}
