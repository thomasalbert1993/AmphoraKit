import CoreData

/// An entity whose tests insert objects with only the values they check, the others filled by the
/// entity: `try Project.fake([.title("Dune")], in: context)`.
///
/// The entity gives a new identifier, and the value of a column the caller left out — asked for
/// that column only, so a required relation isn't created when the caller passes one:
///
/// ```swift
/// extension Lens: FakeProviding {
///     static func fakeID() -> String { UUID().uuidString }
///
///     static func fakeValue(for column: PartialKeyPath<Columns.Type>, in context: DatabaseContext<Schema>) throws -> Assignment? {
///         switch column {
///         case \.name: .name("Lens \(Int.random(in: 1...999))")   // declared by Asset, the parent
///         case \.brand: .brand(try Brand.fake(in: context))
///         default: nil
///         }
///     }
/// }
/// ```
///
/// The columns are the entity's own `Columns`, its parent's included, and the values its own
/// `Assignment`: a sub-entity conforms with its types, not with the root's that `DatabaseObject`
/// ties `Columns` and `Assignment` to. Only a final entity can conform, its `Columns` listing
/// every column (`ColumnListing`).
///
public protocol FakeProviding: IdentifiableDatabaseObject {

    /// The entity's own `Columns`, inferred from `fakeValue(for:in:)`.
    associatedtype FakeColumns: ColumnListing

    /// The entity's own `Assignment`, inferred from `fakeValue(for:in:)`.
    associatedtype FakeAssignment: EntityAssignment where FakeAssignment.Root == RootEntity

    /// A new identifier, for an object the caller gives none.
    static func fakeID() -> ID

    /// The value of a column the caller left out, `nil` to leave it as the model's default.
    ///
    /// - Parameter column: The column: `\.title`.
    static func fakeValue(for column: PartialKeyPath<FakeColumns.Type>, in context: DatabaseContext<Schema>) throws -> FakeAssignment?
}

extension FakeProviding {

    /// Inserts an object with the assignments, every column they leave out given its
    /// `fakeValue(for:in:)`, then calls `didCreate()` and `didUpdate()`.
    ///
    /// - Parameters:
    ///   - id: The identifier, `fakeID()` when `nil`.
    ///   - assignments: The values the caller checks: `[.title("Dune"), .author(user)]`.
    ///
    /// - Throws: As `create(id:in:)`, or the error of a `fakeValue(for:in:)`.
    @discardableResult
    public static func fake(id: ID? = nil, _ assignments: [FakeAssignment] = [], in context: DatabaseContext<Schema>) throws -> Self {
        // The identifier is `id`'s, never a column's value.
        let given = Set(assignments.map(\.storageKey) + [idKey])
        var values: [FakeAssignment] = []
        for column in FakeColumns.allColumns {
            guard let key = FakeColumns.storageKey(of: column), !given.contains(key),
                  let value = try fakeValue(for: column, in: context) else { continue }
            values.append(value)
        }
        values += assignments

        let object = try create(id: id ?? fakeID(), in: context)
        // Rebuilt as the conformance's assignments, the type `update(with:)` takes: the root's.
        nonisolated(unsafe) let rootValues = values.map { Assignment(storageKey: $0.storageKey, storageValue: $0.storageValue) }
        nonisolated(unsafe) let written = object
        context.nsContext.performAndWait {
            written.update(with: rootValues)
        }
        return object
    }

    /// Inserts `count` objects as `fake(id:_:in:)`, the assignments of each given by its index.
    ///
    /// - Throws: As `fake(id:_:in:)`.
    @discardableResult
    public static func fakes(count: Int, in context: DatabaseContext<Schema>, _ assignments: (Int) throws -> [FakeAssignment] = { _ in [] }) throws -> [Self] {
        try (0..<count).map { index in
            try fake(assignments(index), in: context)
        }
    }
}
