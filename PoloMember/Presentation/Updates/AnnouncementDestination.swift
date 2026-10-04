import SwiftUI

/// What a pushed announcement id resolves to. A deep link can name one this device hasn't fetched yet:
/// it loads it first, and says so if the club doesn't have it.
struct AnnouncementDestination: View {
    let viewModel: UpdatesViewModel
    let id: UUID

    var body: some View {
        Group {
            if let announcement = viewModel.announcement(id: id) {
                AnnouncementDetailView(viewModel: viewModel, announcement: announcement)
            } else if viewModel.isRefreshing {
                ProgressView()
            } else {
                ContentUnavailableView(
                    "Update not found", systemImage: "megaphone",
                    description: Text("It may have been removed by the club.")
                )
            }
        }
        .task { await viewModel.loadIfMissing(id) }
    }
}
