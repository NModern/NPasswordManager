import KdbxKit

/// `KdbxKit.Group` collides by name with `SwiftUI.Group<Content>`. A typealias declared in this
/// module takes priority over same-named imports, so this makes the bare name `Group` unambiguous
/// everywhere in this target without qualifying every call site as `KdbxKit.Group`.
typealias Group = KdbxKit.Group
