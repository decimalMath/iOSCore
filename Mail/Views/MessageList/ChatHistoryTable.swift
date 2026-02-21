import SwiftUI
import UIKit
import Combine
import Storage

class InvertedTableViewController: UITableViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        tableView.transform = CGAffineTransform(scaleX: 1, y: -1)
    }
}

// A reusable wrapper for UITableView to use within SwiftUI
struct ChatHistoryTable<Data, Content>: UIViewControllerRepresentable where Data: RandomAccessCollection, Data.Element: Identifiable, Data.Element: Storable, Data.Element: Equatable, Content: View, Data: ObservableObject {

    // for this tableview the data is not a repository.
    // it uses the RandomAccessCollection
    @ObservedObject var data: Data

    // A closure that defines the view for each row
    let content: (Data.Element) -> Content

    @Binding var scrollToIndex: Int?

    func makeUIViewController(context: Context) -> UITableViewController {
        let controller = InvertedTableViewController()
        controller.tableView.dataSource = context.coordinator
        controller.tableView.delegate = context.coordinator
        controller.tableView.prefetchDataSource = context.coordinator
        controller.tableView.separatorStyle = .none
        controller.tableView.estimatedRowHeight = 44
        controller.tableView.rowHeight = UITableView.automaticDimension

        // Register the cell
        controller.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")

        return controller
    }

    func updateUIViewController(_ uiViewController: UITableViewController, context: Context) {
        uiViewController.tableView.reloadData()

        defer {
            DispatchQueue.main.async {
                scrollToIndex = nil
            }
        }

        guard let index = scrollToIndex, data.count > index else { return }

        let invertedIndex = data.count - 1 - index
        let indexPath = IndexPath(row: invertedIndex, section: 0)
        uiViewController.tableView.scrollToRow(at: indexPath, at: .top, animated: false)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UITableViewDataSource, UITableViewDelegate, UITableViewDataSourcePrefetching {
        let parent: ChatHistoryTable

        init(_ parent: ChatHistoryTable) {
            self.parent = parent
        }

        func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
            return parent.data.count
        }

        func tableView(_ tableView: UITableView, prefetchRowsAt indexPaths: [IndexPath]) {
            let invertedIndex = parent.data.count - 1 - indexPaths.first!.row
            let dataIndex = parent.data.index(parent.data.startIndex, offsetBy: invertedIndex)
            // triggers the internal pre-caching system 
            _ = parent.data[dataIndex]
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
            let invertedIndex = parent.data.count - 1 - indexPath.row
            let dataIndex = parent.data.index(parent.data.startIndex, offsetBy: invertedIndex)

            // Clear existing content
            cell.contentView.subviews.forEach { $0.removeFromSuperview() }

            if indexPath.row < parent.data.count {
                let item = parent.data[dataIndex]
                let hostingController = UIHostingController(rootView: parent.content(item))
                hostingController.view.backgroundColor = .clear
                cell.contentView.addSubview(hostingController.view)
                hostingController.view.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    hostingController.view.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                    hostingController.view.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
                    hostingController.view.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                    hostingController.view.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor)
                ])

                // Invert the cell's content view to counter the table view's inversion
                cell.contentView.transform = CGAffineTransform(scaleX: 1, y: -1)
            } else {
                // Handle the case where the index is out of bounds
                cell.textLabel?.text = "Data not available"
                cell.contentView.transform = .identity
            }

            return cell
        }
    }
}
