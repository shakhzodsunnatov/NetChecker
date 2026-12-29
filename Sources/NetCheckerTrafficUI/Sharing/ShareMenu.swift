import SwiftUI
import NetCheckerTrafficCore

/// Пункты отправки запроса. Используются в меню карточки, списка и режима выбора.
struct ShareActions: View {
    /// Записи читаются при нажатии: пока меню открыто, ответ мог прийти
    let records: () -> [TrafficRecord]
    var destinations = TrafficSharing.Destination.allCases

    var body: some View {
        ForEach(destinations, id: \.self) { destination in
            Button {
                TrafficSharing.send(records(), to: destination)
            } label: {
                Label(destination.title, systemImage: destination.systemImage)
            }
        }
    }
}
