import Foundation

enum CSVImportError: LocalizedError {
    case emptyFile
    case unreadableFile
    case unterminatedQuote

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            "The CSV file is empty."
        case .unreadableFile:
            "The selected file could not be read as text."
        case .unterminatedQuote:
            "The CSV file contains an unterminated quoted field."
        }
    }
}

struct CSVTable {
    let headers: [String]
    let rows: [CSVRow]
}

struct CSVRow {
    let rowNumber: Int
    let valuesByHeader: [String: String]

    static func normalizedHeader(_ header: String) -> String {
        header
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "_")
    }
}

enum RecipientCSVParser {
    static func parse(_ text: String) throws -> CSVTable {
        let delimiter = detectDelimiter(in: text)
        let parsedRows = try parseRows(text, delimiter: delimiter)
            .filter { row in
                row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }

        guard let headerRow = parsedRows.first else {
            throw CSVImportError.emptyFile
        }

        let headers = headerRow.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let rows = parsedRows.dropFirst().enumerated().map { index, values in
            var valuesByHeader: [String: String] = [:]
            for (columnIndex, header) in headers.enumerated() where columnIndex < values.count {
                let normalized = CSVRow.normalizedHeader(header)
                if !normalized.isEmpty {
                    valuesByHeader[normalized] = values[columnIndex]
                }
            }
            return CSVRow(rowNumber: index + 2, valuesByHeader: valuesByHeader)
        }

        return CSVTable(headers: headers, rows: rows)
    }

    private static func detectDelimiter(in text: String) -> Character {
        var inQuotes = false
        var commaCount = 0
        var tabCount = 0
        var sawNonWhitespace = false

        for character in text {
            if character == "\"" {
                inQuotes.toggle()
                sawNonWhitespace = true
            } else if !inQuotes {
                if character == "\n" || character == "\r" || character == "\r\n" {
                    if sawNonWhitespace {
                        break
                    }
                    commaCount = 0
                    tabCount = 0
                    continue
                }
                if character == "," {
                    commaCount += 1
                    sawNonWhitespace = true
                } else if character == "\t" {
                    tabCount += 1
                } else if !character.isWhitespace {
                    sawNonWhitespace = true
                }
            }
        }

        return tabCount > commaCount ? "\t" : ","
    }

    private static func parseRows(_ text: String, delimiter: Character) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        func endField() {
            row.append(field)
            field = ""
        }

        func endRow() {
            endField()
            rows.append(row)
            row = []
        }

        while index < text.endIndex {
            let character = text[index]
            let nextIndex = text.index(after: index)

            if inQuotes {
                if character == "\"" {
                    if nextIndex < text.endIndex && text[nextIndex] == "\"" {
                        field.append("\"")
                        index = text.index(after: nextIndex)
                    } else {
                        inQuotes = false
                        index = nextIndex
                    }
                } else {
                    field.append(character)
                    index = nextIndex
                }
                continue
            }

            switch character {
            case "\"" where field.allSatisfy { $0 == " " }:
                field = ""
                inQuotes = true
                index = nextIndex
            case delimiter:
                endField()
                index = nextIndex
            case "\r\n":
                endRow()
                index = nextIndex
            case "\n":
                endRow()
                index = nextIndex
            case "\r":
                endRow()
                if nextIndex < text.endIndex && text[nextIndex] == "\n" {
                    index = text.index(after: nextIndex)
                } else {
                    index = nextIndex
                }
            default:
                field.append(character)
                index = nextIndex
            }
        }

        if inQuotes {
            throw CSVImportError.unterminatedQuote
        }

        if !field.isEmpty || !row.isEmpty {
            endRow()
        }

        return rows
    }
}
