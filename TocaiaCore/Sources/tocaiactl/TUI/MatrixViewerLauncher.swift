import Foundation
import SwiftTUI
import TocaiaCore

func launchMatrixViewer(report: MatrixReport) {
    Application(rootView: MatrixViewerApp(report: report)).start()
}
