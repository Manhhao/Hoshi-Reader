import AEXML
import Foundation

extension AEXMLDocument {
    public convenience init(trimming data: Data) throws {
        try self.init(xml: data.drop { [0x09, 0x0A, 0x0D, 0x20].contains($0) })
    }
}
