// DocxParser — extract interview Q&A from a .docx using Word heading styles.
//   Heading 1 (or "标题 1") -> theme
//   Heading 2 (or "标题 2") -> question (leading "1." style numbering stripped)
//   any other paragraph      -> answer paragraph bound to the current question
// Images and rich-text formatting are intentionally ignored (text only).

import Foundation

func isHeading(_ style: String, level: Int) -> Bool {
    let s = style.lowercased().filter { !$0.isWhitespace }
    return s == "heading\(level)" || s == "标题\(level)" || s == "\(level)"
}

func stripLeadingNumber(_ s: String) -> String {
    guard let re = try? NSRegularExpression(pattern: "^\\s*\\d+[.、)]\\s*") else { return s }
    let ns = NSRange(s.startIndex..., in: s)
    if let m = re.firstMatch(in: s, options: [], range: ns),
       let r = Range(m.range, in: s) {
        return String(s[r.upperBound...])
    }
    return s
}

final class DocxXMLDelegate: NSObject, XMLParserDelegate {
    private struct Paragraph { var style = ""; var text = "" }
    private var paragraphs: [Paragraph] = []
    private var cur = Paragraph()
    private var inText = false
    private var textBuf = ""

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String : String] = [:]) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        switch local {
        case "p":
            cur = Paragraph()
        case "pStyle":
            if let v = attributeDict["w:val"] ?? attributeDict["val"] {
                cur.style = v
            }
        case "t":
            inText = true
            textBuf = ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { textBuf += string }
    }

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
        switch local {
        case "t":
            cur.text += textBuf
            inText = false
        case "p":
            paragraphs.append(cur)
        default:
            break
        }
    }

    func buildData() -> [[String: Any]] {
        var out: [[String: Any]] = []
        var themeIndex = -1

        for p in paragraphs {
            let text = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }

            if isHeading(p.style, level: 1) {
                out.append(["theme": text, "items": [] as [[String: Any]]])
                themeIndex = out.count - 1
            } else if isHeading(p.style, level: 2) {
                if themeIndex < 0 {
                    out.append(["theme": "Interview Prep", "items": [] as [[String: Any]]])
                    themeIndex = out.count - 1
                }
                let q = stripLeadingNumber(text)
                var items = out[themeIndex]["items"] as! [[String: Any]]
                items.append(["q": q, "a": [] as [String]])
                out[themeIndex]["items"] = items
            } else {
                // answer paragraph -> attach to the last question of the current theme
                guard themeIndex >= 0 else { continue }
                var items = out[themeIndex]["items"] as! [[String: Any]]
                guard !items.isEmpty else { continue }
                var a = items[items.count - 1]["a"] as! [String]
                a.append(text)
                items[items.count - 1]["a"] = a
                out[themeIndex]["items"] = items
            }
        }
        return out
    }
}

func parseDocx(_ path: String) -> [[String: Any]] {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    task.arguments = ["-p", path, "word/document.xml"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = Pipe()
    do { try task.run() } catch { return [] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard !data.isEmpty else { return [] }

    let parser = XMLParser(data: data)
    let delegate = DocxXMLDelegate()
    parser.delegate = delegate
    parser.parse()
    return delegate.buildData()
}
