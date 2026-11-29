import Foundation

final class DataChunker {
    private let data: Data
    private let chunkSize: Int
    private var offset: Int = 0

    init(data: Data, maxChunkSize: Int) {
        self.data = data
        self.chunkSize = max(1, maxChunkSize)
    }

    var isComplete: Bool {
        offset >= data.count
    }

    func nextChunk() -> Data? {
        guard !isComplete else {
            return nil
        }
        let length = min(chunkSize, data.count - offset)
        let end = offset + length
        let slice = data.subdata(in: offset..<end)
        offset = end
        return slice
    }
}
