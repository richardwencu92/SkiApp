import ContactsUI
import MessageUI
import SwiftUI

struct InviteMessageComposer: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let message: String
    var recipient: String? = nil

    static var canSendText: Bool {
        MFMessageComposeViewController.canSendText()
    }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let composer = MFMessageComposeViewController()
        composer.messageComposeDelegate = context.coordinator
        composer.body = message
        composer.recipients = recipient.map { [$0] }
        return composer
    }

    func updateUIViewController(_ composer: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: dismiss)
    }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func messageComposeViewController(
            _ controller: MFMessageComposeViewController,
            didFinishWith result: MessageComposeResult
        ) {
            dismiss()
        }
    }
}

extension View {
    func inviteContactPicker(isPresented: Binding<Bool>, onSelect: @escaping (String) -> Void) -> some View {
        modifier(InviteContactPickerPresentation(isPresented: isPresented, onSelect: onSelect))
    }
}

private struct InviteContactPickerPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let onSelect: (String) -> Void
    @State private var selectedNumber: String?

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: {
            guard let number = selectedNumber else { return }
            selectedNumber = nil
            onSelect(number)
        }) {
            InviteContactPicker { number in
                selectedNumber = number
                isPresented = false
            }
        }
    }
}

private struct InviteContactPicker: UIViewControllerRepresentable {
    let onFinish: (String?) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        picker.predicateForSelectionOfProperty = NSPredicate(format: "key == %@", CNContactPhoneNumbersKey)
        return picker
    }

    func updateUIViewController(_ picker: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onFinish: (String?) -> Void

        init(onFinish: @escaping (String?) -> Void) { self.onFinish = onFinish }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            onFinish(contact.phoneNumbers.first?.value.stringValue)
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            onFinish((property.value as? CNPhoneNumber)?.stringValue)
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            onFinish(nil)
        }
    }
}
