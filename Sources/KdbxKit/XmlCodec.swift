import Foundation

/// Builds/parses the KeePass2 database XML (the decompressed, decrypted KDBX payload after the
/// inner header).
///
/// Two rules keep other apps' vaults intact:
/// 0. Protected values never sit as plain text in the in-memory XML tree: they're converted to
///    `ProtectedBytes` blobs on load and back to the file's keystream only while writing.
/// 1. Protected values are XORed against the inner stream cipher in *document order across the
///    whole file* — including values inside entry `History` records, which we don't model. Reading
///    or writing only the modelled fields would desync the keystream and garble every later value.
///    So the whole document is decrypted once on load and re-encrypted once on save.
/// 2. Anything we don't model (history, attachments, tags, auto-type, custom data, colors,
///    deleted-object records, Meta settings…) is kept as the original XML and written back.
enum XmlCodec {
    static let generatorName = "NPasswordManager"

    struct ParsedDocument {
        var rootGroup: Group
        var databaseName: String
        var meta: XMLElement?
        /// Children of `<Root>` other than the root group, e.g. `<DeletedObjects>`.
        var rootExtras: [XMLElement]
        var recycleBinEnabled: Bool
        var recycleBinID: UUID?
        var historyMaxItems: Int
    }

    // MARK: - Writing

    struct SerializedDocument {
        var xml: Data
        /// The binaries still in use, in the order the XML's `Ref` indices now point at.
        var binaries: [Data]
    }

    static func serialize(
        rootGroup: Group,
        databaseName: String,
        meta preservedMeta: XMLElement?,
        rootExtras: [XMLElement],
        recycleBinEnabled: Bool,
        recycleBinID: UUID?,
        binaries: [Data] = [],
        historyMaxItems: Int = 10,
        innerStream: InnerStreamCipher
    ) -> SerializedDocument {
        let keePassFile = XMLElement(name: "KeePassFile")

        let meta: XMLElement
        if let copy = preservedMeta?.copy() as? XMLElement {
            meta = copy
            setText(meta, "DatabaseName", databaseName, insertAfter: ["Generator"])
        } else {
            meta = XMLElement(name: "Meta")
            meta.addChild(textElement("Generator", generatorName))
            meta.addChild(textElement("DatabaseName", databaseName))
            let memProt = XMLElement(name: "MemoryProtection")
            memProt.addChild(textElement("ProtectTitle", "False"))
            memProt.addChild(textElement("ProtectUserName", "False"))
            memProt.addChild(textElement("ProtectPassword", "True"))
            memProt.addChild(textElement("ProtectURL", "False"))
            memProt.addChild(textElement("ProtectNotes", "False"))
            meta.addChild(memProt)
        }
        setText(meta, "RecycleBinEnabled", recycleBinEnabled ? "True" : "False")
        setText(meta, "RecycleBinUUID", (recycleBinID ?? UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0))).rfc4122.base64EncodedString())
        setText(meta, "HistoryMaxItems", String(historyMaxItems))
        keePassFile.addChild(meta)

        let root = XMLElement(name: "Root")
        root.addChild(groupElement(rootGroup))
        for extra in rootExtras {
            if let copy = extra.copy() as? XMLElement { root.addChild(copy) }
        }
        keePassFile.addChild(root)

        let usedBinaries = compactBinaries(in: keePassFile, binaries: binaries)

        // Every protected value in the finished document (modelled fields and preserved history
        // alike) is encrypted in one pass, in document order — see the type comment.
        forEachProtectedValue(in: keePassFile) { valueEl in
            let secret = ProtectedBytes(blobBase64: valueEl.stringValue ?? "") ?? ProtectedBytes(Data())
            valueEl.stringValue = secret.withPlaintext { innerStream.process($0) }.base64EncodedString()
        }

        let document = XMLDocument(rootElement: keePassFile)
        document.version = "1.0"
        document.characterEncoding = "utf-8"

        // XMLDocument already emits its own "<?xml ...?>" declaration since version/characterEncoding
        // are set above; prepending another one here would produce two declarations and fail to parse.
        let body = document.xmlString(options: [])
        return SerializedDocument(xml: Data(body.utf8), binaries: usedBinaries)
    }

    /// Attachments are stored once in a shared list and referenced by index (`<Value Ref="n"/>`).
    /// Drops binaries nothing points at any more (removed attachments, deleted entries) and
    /// renumbers every reference — including those inside preserved history records — to match.
    private static func compactBinaries(in root: XMLElement, binaries: [Data]) -> [Data] {
        var refElements: [(element: XMLElement, index: Int)] = []
        func walk(_ element: XMLElement) {
            if element.name == "Binary",
               let value = firstChild(element, named: "Value"),
               let ref = value.attribute(forName: "Ref")?.stringValue, let index = Int(ref) {
                refElements.append((element, index))
            }
            for child in element.children ?? [] {
                if let childEl = child as? XMLElement { walk(childEl) }
            }
        }
        walk(root)

        let used = Set(refElements.map(\.index).filter { binaries.indices.contains($0) }).sorted()
        let newIndex = Dictionary(uniqueKeysWithValues: used.enumerated().map { ($1, $0) })
        for (element, oldIndex) in refElements {
            if let new = newIndex[oldIndex] {
                firstChild(element, named: "Value")?.attribute(forName: "Ref")?.stringValue = String(new)
            } else {
                element.detach() // points past the end of the binary list: nothing to attach
            }
        }
        return used.map { binaries[$0] }
    }

    private static func textElement(_ name: String, _ value: String) -> XMLElement {
        XMLElement(name: name, stringValue: value)
    }

    /// Sets the text of child `name`, creating it right after the first of `insertAfter` that
    /// exists (or at the end) when it's missing.
    private static func setText(_ parent: XMLElement, _ name: String, _ value: String, insertAfter predecessors: [String] = []) {
        if let existing = firstChild(parent, named: name) {
            existing.stringValue = value
            return
        }
        let new = textElement(name, value)
        for predecessor in predecessors {
            if let anchor = firstChild(parent, named: predecessor) {
                parent.insertChild(new, at: anchor.index + 1)
                return
            }
        }
        parent.addChild(new)
    }

    /// Sets the child's text, or removes the child when `value` is nil.
    private static func setOptionalText(_ parent: XMLElement, _ name: String, _ value: String?, insertAfter predecessors: [String]) {
        if let value {
            setText(parent, name, value, insertAfter: predecessors)
        } else if let existing = firstChild(parent, named: name) {
            existing.detach()
        }
    }

    /// Sets or removes an optional UUID child (e.g. `PreviousParentGroup`).
    private static func setOptionalUUID(_ parent: XMLElement, _ name: String, _ value: UUID?, insertAfter predecessors: [String]) {
        if let value {
            setText(parent, name, value.rfc4122.base64EncodedString(), insertAfter: predecessors)
        } else if let existing = firstChild(parent, named: name) {
            existing.detach()
        }
    }

    private static func groupElement(_ group: Group) -> XMLElement {
        let el: XMLElement
        if let copy = group.preservedXML?.copy() as? XMLElement {
            el = copy
            for child in children(el, named: "Entry") + children(el, named: "Group") { child.detach() }
            setText(el, "UUID", group.id.rfc4122.base64EncodedString())
            setText(el, "Name", group.name, insertAfter: ["UUID"])
            setOptionalText(el, "Notes", group.notes.isEmpty ? nil : group.notes, insertAfter: ["Name", "UUID"])
            setText(el, "IconID", String(group.iconID), insertAfter: ["Notes", "Name", "UUID"])
            updateTimes(in: el, group.times, insertAfter: ["IconID", "Name", "UUID"])
            setText(el, "IsExpanded", group.isExpanded ? "True" : "False", insertAfter: ["Times"])
            setOptionalUUID(el, "PreviousParentGroup", group.previousParentGroupID, insertAfter: ["Times"])
        } else {
            el = XMLElement(name: "Group")
            el.addChild(textElement("UUID", group.id.rfc4122.base64EncodedString()))
            el.addChild(textElement("Name", group.name))
            if !group.notes.isEmpty { el.addChild(textElement("Notes", group.notes)) }
            el.addChild(textElement("IconID", String(group.iconID)))
            el.addChild(timesElement(group.times))
            el.addChild(textElement("IsExpanded", group.isExpanded ? "True" : "False"))
            setOptionalUUID(el, "PreviousParentGroup", group.previousParentGroupID, insertAfter: ["Times"])
        }

        for entry in group.entries {
            el.addChild(entryElement(entry))
        }
        for sub in group.groups {
            el.addChild(groupElement(sub))
        }
        return el
    }

    private static func entryElement(_ entry: Entry) -> XMLElement {
        let el: XMLElement
        var stringInsertIndex: Int?
        if let copy = entry.preservedXML?.copy() as? XMLElement {
            el = copy
            setText(el, "UUID", entry.id.rfc4122.base64EncodedString())
            setText(el, "IconID", String(entry.iconID), insertAfter: ["UUID"])
            updateTimes(in: el, entry.times, insertAfter: ["Tags", "OverrideURL", "BackgroundColor", "ForegroundColor", "IconID", "UUID"])
            setOptionalUUID(el, "PreviousParentGroup", entry.previousParentGroupID, insertAfter: ["Times"])
            setOptionalText(el, "Tags", entry.tags.isEmpty ? nil : entry.tags.joined(separator: ";"),
                            insertAfter: ["OverrideURL", "BackgroundColor", "ForegroundColor", "IconID", "UUID"])
            for oldBinary in children(el, named: "Binary") { oldBinary.detach() }
            for oldHistory in children(el, named: "History") { oldHistory.detach() }
            let oldStrings = children(el, named: "String")
            stringInsertIndex = oldStrings.first?.index
            for old in oldStrings { old.detach() }
            if stringInsertIndex == nil, let times = firstChild(el, named: "Times") {
                stringInsertIndex = times.index + 1
            }
        } else {
            el = XMLElement(name: "Entry")
            el.addChild(textElement("UUID", entry.id.rfc4122.base64EncodedString()))
            el.addChild(textElement("IconID", String(entry.iconID)))
            if !entry.tags.isEmpty { el.addChild(textElement("Tags", entry.tags.joined(separator: ";"))) }
            el.addChild(timesElement(entry.times))
            setOptionalUUID(el, "PreviousParentGroup", entry.previousParentGroupID, insertAfter: ["Times"])
        }

        for (offset, field) in entry.fields.enumerated() {
            let stringEl = XMLElement(name: "String")
            stringEl.addChild(textElement("Key", field.key))
            let valueEl = XMLElement(name: "Value")
            if field.isProtected {
                valueEl.addAttribute(XMLNode.attribute(withName: "Protected", stringValue: "True") as! XMLNode)
            }
            // Protected values go into the tree as in-memory-encrypted blobs; the final pass in
            // `serialize` turns them into the file's inner-stream ciphertext.
            valueEl.stringValue = field.protectedBlob ?? field.value
            stringEl.addChild(valueEl)
            if let base = stringInsertIndex {
                el.insertChild(stringEl, at: base + offset)
            } else {
                el.addChild(stringEl)
            }
        }

        for (offset, attachment) in entry.attachments.enumerated() {
            let binaryEl = XMLElement(name: "Binary")
            binaryEl.addChild(textElement("Key", attachment.name))
            let valueEl = XMLElement(name: "Value")
            valueEl.addAttribute(XMLNode.attribute(withName: "Ref", stringValue: String(attachment.binaryIndex)) as! XMLNode)
            binaryEl.addChild(valueEl)
            if let base = stringInsertIndex {
                el.insertChild(binaryEl, at: base + entry.fields.count + offset)
            } else {
                el.addChild(binaryEl)
            }
        }

        applyAutoType(entry.autoType, to: el)

        if !entry.history.isEmpty {
            let historyEl = XMLElement(name: "History")
            for version in entry.history { historyEl.addChild(entryElement(version)) }
            if let customData = firstChild(el, named: "CustomData") {
                el.insertChild(historyEl, at: customData.index)
            } else {
                el.addChild(historyEl)
            }
        }
        return el
    }

    /// Writes the entry's Auto-Type settings into its `<AutoType>` element, keeping any child we
    /// don't model (e.g. DataTransferObfuscation). A default setup on an entry that never had the
    /// element writes nothing.
    private static func applyAutoType(_ autoType: EntryAutoType, to entryEl: XMLElement) {
        let el: XMLElement
        if let existing = firstChild(entryEl, named: "AutoType") {
            el = existing
        } else if autoType.isDefault {
            return
        } else {
            el = XMLElement(name: "AutoType")
            el.addChild(textElement("DataTransferObfuscation", "0"))
            entryEl.addChild(el)
        }
        setText(el, "Enabled", autoType.enabled ? "True" : "False")
        setOptionalText(el, "DefaultSequence", autoType.defaultSequence.isEmpty ? nil : autoType.defaultSequence,
                        insertAfter: ["DataTransferObfuscation", "Enabled"])
        for old in children(el, named: "Association") { old.detach() }
        for association in autoType.associations {
            let associationEl = XMLElement(name: "Association")
            associationEl.addChild(textElement("Window", association.window))
            associationEl.addChild(textElement("KeystrokeSequence", association.sequence))
            el.addChild(associationEl)
        }
    }

    private static func timesElement(_ times: EntryTimes) -> XMLElement {
        let el = XMLElement(name: "Times")
        el.addChild(textElement("CreationTime", KdbxDate.encode(times.creation)))
        el.addChild(textElement("LastModificationTime", KdbxDate.encode(times.lastModification)))
        el.addChild(textElement("LastAccessTime", KdbxDate.encode(times.lastAccess)))
        el.addChild(textElement("ExpiryTime", KdbxDate.encode(times.expiry)))
        el.addChild(textElement("Expires", times.expires ? "True" : "False"))
        el.addChild(textElement("UsageCount", "0"))
        el.addChild(textElement("LocationChanged", KdbxDate.encode(times.lastModification)))
        return el
    }

    /// Updates the modelled time fields in place, leaving `UsageCount`, `LocationChanged` and
    /// anything else already in `<Times>` as it was.
    private static func updateTimes(in parent: XMLElement, _ times: EntryTimes, insertAfter predecessors: [String]) {
        guard let timesEl = firstChild(parent, named: "Times") else {
            let new = timesElement(times)
            for predecessor in predecessors {
                if let anchor = firstChild(parent, named: predecessor) {
                    parent.insertChild(new, at: anchor.index + 1)
                    return
                }
            }
            parent.addChild(new)
            return
        }
        setText(timesEl, "CreationTime", KdbxDate.encode(times.creation))
        setText(timesEl, "LastModificationTime", KdbxDate.encode(times.lastModification))
        setText(timesEl, "LastAccessTime", KdbxDate.encode(times.lastAccess))
        setText(timesEl, "ExpiryTime", KdbxDate.encode(times.expiry))
        setText(timesEl, "Expires", times.expires ? "True" : "False")
    }

    // MARK: - Reading

    static func parse(data: Data, innerStream: InnerStreamCipher) throws -> ParsedDocument {
        let document = try XMLDocument(data: data, options: [])
        guard let keePassFile = document.rootElement(), keePassFile.name == "KeePassFile" else {
            throw KdbxError.malformedXml("Missing <KeePassFile> root element")
        }
        guard let rootEl = firstChild(keePassFile, named: "Root"),
              let groupEl = firstChild(rootEl, named: "Group") else {
            throw KdbxError.malformedXml("Missing <Root><Group> element")
        }

        // Decrypt every protected value in document order *first* (history records included), so
        // the keystream stays in sync no matter what we do or don't model afterwards.
        var decryptionError: KdbxError?
        forEachProtectedValue(in: keePassFile) { valueEl in
            guard decryptionError == nil else { return }
            let rawText = valueEl.stringValue ?? ""
            guard let ciphertext = Data(base64Encoded: rawText) else {
                decryptionError = .malformedXml("A protected value is not valid base64")
                return
            }
            // Straight from the file's keystream into the in-memory encrypted form: the plaintext
            // exists only in this local buffer, which is zeroed immediately.
            var plain = innerStream.process(ciphertext)
            valueEl.stringValue = ProtectedBytes(plain).blobBase64
            ProtectedBytes.zero(&plain)
        }
        if let decryptionError { throw decryptionError }

        var databaseName = "Database"
        let metaEl = firstChild(keePassFile, named: "Meta")
        if let metaEl, let nameEl = firstChild(metaEl, named: "DatabaseName"),
           let value = nameEl.stringValue, !value.isEmpty {
            databaseName = value
        }

        let rootExtras = (rootEl.children ?? [])
            .compactMap { $0 as? XMLElement }
            .filter { $0 !== groupEl }
            .compactMap { $0.copy() as? XMLElement }

        var recycleBinEnabled = true
        var recycleBinID: UUID?
        var historyMaxItems = 10
        if let metaEl {
            if let text = firstChild(metaEl, named: "HistoryMaxItems")?.stringValue, let value = Int(text) {
                historyMaxItems = value
            }
            if let text = firstChild(metaEl, named: "RecycleBinEnabled")?.stringValue {
                recycleBinEnabled = text.caseInsensitiveCompare("false") != .orderedSame
            }
            if let idEl = firstChild(metaEl, named: "RecycleBinUUID") {
                let id = parseUUID(idEl)
                // An all-zero UUID means "no recycle bin created yet".
                recycleBinID = id.rfc4122 == Data(repeating: 0, count: 16) ? nil : id
            }
        }

        return ParsedDocument(
            rootGroup: parseGroup(groupEl),
            databaseName: databaseName,
            meta: metaEl?.copy() as? XMLElement,
            rootExtras: rootExtras,
            recycleBinEnabled: recycleBinEnabled,
            recycleBinID: recycleBinID,
            historyMaxItems: historyMaxItems
        )
    }

    /// Visits every `<Value Protected="True">` in document (pre-order) order.
    private static func forEachProtectedValue(in element: XMLElement, _ body: (XMLElement) -> Void) {
        if element.name == "Value",
           element.attribute(forName: "Protected")?.stringValue?.caseInsensitiveCompare("true") == .orderedSame {
            body(element)
        }
        for child in element.children ?? [] {
            if let childEl = child as? XMLElement { forEachProtectedValue(in: childEl, body) }
        }
    }

    private static func firstChild(_ element: XMLElement, named name: String) -> XMLElement? {
        element.children?.first(where: { $0.name == name }) as? XMLElement
    }

    private static func children(_ element: XMLElement, named name: String) -> [XMLElement] {
        (element.children ?? []).compactMap { $0 as? XMLElement }.filter { $0.name == name }
    }

    private static func parseUUID(_ element: XMLElement) -> UUID {
        guard let text = element.stringValue, let data = Data(base64Encoded: text), let uuid = UUID(rfc4122: data) else {
            return UUID()
        }
        return uuid
    }

    private static func parseTimes(_ parent: XMLElement) -> EntryTimes {
        guard let timesEl = firstChild(parent, named: "Times") else { return .now() }
        func date(_ name: String) -> Date {
            guard let el = firstChild(timesEl, named: name), let s = el.stringValue, let d = KdbxDate.decode(s) else {
                return Date()
            }
            return d
        }
        let expires = firstChild(timesEl, named: "Expires")?.stringValue?.caseInsensitiveCompare("true") == .orderedSame
        return EntryTimes(
            creation: date("CreationTime"),
            lastModification: date("LastModificationTime"),
            lastAccess: date("LastAccessTime"),
            expiry: date("ExpiryTime"),
            expires: expires
        )
    }

    private static func parseGroup(_ element: XMLElement) -> Group {
        let id = firstChild(element, named: "UUID").map(parseUUID) ?? UUID()
        let name = firstChild(element, named: "Name")?.stringValue ?? "Group"
        let iconID = Int32(firstChild(element, named: "IconID")?.stringValue ?? "48") ?? 48
        let times = parseTimes(element)
        // Defaults to expanded when absent (e.g. a file from elsewhere that omits the field).
        let isExpanded = firstChild(element, named: "IsExpanded")?.stringValue?.caseInsensitiveCompare("false") != .orderedSame

        let entries = children(element, named: "Entry").map(parseEntry)
        let subgroups = children(element, named: "Group").map(parseGroup)

        let group = Group(id: id, name: name, iconID: iconID, times: times, groups: subgroups, entries: entries, isExpanded: isExpanded)
        group.preservedXML = element
        group.previousParentGroupID = firstChild(element, named: "PreviousParentGroup").map(parseUUID)
        group.notes = firstChild(element, named: "Notes")?.stringValue ?? ""
        group.defaultAutoTypeSequence = firstChild(element, named: "DefaultAutoTypeSequence")?.stringValue ?? ""
        switch firstChild(element, named: "EnableAutoType")?.stringValue?.lowercased() {
        case "true": group.enableAutoType = true
        case "false": group.enableAutoType = false
        default: group.enableAutoType = nil
        }
        return group
    }

    private static func parseEntry(_ element: XMLElement) -> Entry {
        let id = firstChild(element, named: "UUID").map(parseUUID) ?? UUID()
        let iconID = Int32(firstChild(element, named: "IconID")?.stringValue ?? "0") ?? 0
        let times = parseTimes(element)

        var fields: [EntryField] = []
        for stringEl in children(element, named: "String") {
            guard let key = firstChild(stringEl, named: "Key")?.stringValue,
                  let valueEl = firstChild(stringEl, named: "Value") else { continue }
            let isProtected = (valueEl.attribute(forName: "Protected")?.stringValue)?.caseInsensitiveCompare("true") == .orderedSame
            if isProtected {
                let secret = ProtectedBytes(blobBase64: valueEl.stringValue ?? "") ?? ProtectedBytes(Data())
                fields.append(EntryField(key: key, secret: secret))
            } else {
                fields.append(EntryField(key: key, value: valueEl.stringValue ?? "", isProtected: false))
            }
        }
        let entry = Entry(id: id, iconID: iconID, times: times, fields: fields)
        entry.preservedXML = element
        entry.previousParentGroupID = firstChild(element, named: "PreviousParentGroup").map(parseUUID)
        entry.tags = Entry.parseTags(firstChild(element, named: "Tags")?.stringValue ?? "")
        if let autoTypeEl = firstChild(element, named: "AutoType") {
            var autoType = EntryAutoType()
            if let enabled = firstChild(autoTypeEl, named: "Enabled")?.stringValue {
                autoType.enabled = enabled.caseInsensitiveCompare("false") != .orderedSame
            }
            autoType.defaultSequence = firstChild(autoTypeEl, named: "DefaultSequence")?.stringValue ?? ""
            for associationEl in children(autoTypeEl, named: "Association") {
                autoType.associations.append(AutoTypeAssociation(
                    window: firstChild(associationEl, named: "Window")?.stringValue ?? "",
                    sequence: firstChild(associationEl, named: "KeystrokeSequence")?.stringValue ?? ""
                ))
            }
            entry.autoType = autoType
        }
        if let historyEl = firstChild(element, named: "History") {
            entry.history = children(historyEl, named: "Entry").map(parseEntry)
        }
        for binaryEl in children(element, named: "Binary") {
            guard let name = firstChild(binaryEl, named: "Key")?.stringValue,
                  let ref = firstChild(binaryEl, named: "Value")?.attribute(forName: "Ref")?.stringValue,
                  let index = Int(ref) else { continue }
            entry.attachments.append(EntryAttachment(name: name, binaryIndex: index))
        }
        return entry
    }
}
