// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeCore

@Suite struct HierarchyTests {
    /// Builds a tree:  root - a - a1, a2 ;  root - b
    private func sampleTree() -> (World, root: Entity, a: Entity, a1: Entity, a2: Entity, b: Entity) {
        var w = World()
        let root = w.spawn(), a = w.spawn(), a1 = w.spawn(), a2 = w.spawn(), b = w.spawn()
        w.setParent(root, to: nil)
        w.setParent(a, to: root)
        w.setParent(b, to: root)
        w.setParent(a1, to: a)
        w.setParent(a2, to: a)
        return (w, root, a, a1, a2, b)
    }

    @Test func treeOrderIsPreOrderWithSiblingsInOrder() {
        var (w, root, a, a1, a2, b) = sampleTree()
        #expect(w.treeOrder() == [root, a, a1, a2, b])
        #expect(w.children(of: root) == [a, b])
        #expect(w.children(of: nil) == [root])
        #expect(w.parent(of: a1) == a)
    }

    @Test func insertingAtAnIndexReordersSiblings() {
        var (w, root, a, _, _, b) = sampleTree()
        let c = w.spawn()
        w.setParent(c, to: root, at: 0)
        #expect(w.children(of: root) == [c, a, b])
        w.setParent(b, to: root, at: 0)   // move within the same list
        #expect(w.children(of: root) == [b, c, a])
        #expect(w[b, ChildOrder.self]?.index == 0)
        #expect(w[a, ChildOrder.self]?.index == 2)
    }

    @Test func reparentMovesTheWholeSubtree() {
        var (w, root, a, a1, a2, b) = sampleTree()
        w.setParent(a, to: b)
        #expect(w.treeOrder() == [root, b, a, a1, a2])
        #expect(w.children(of: root) == [b])
        #expect(w.isAncestor(root, of: a2))
        #expect(!w.isAncestor(a2, of: root))
    }

    @Test func destroyCascadesToTheSubtreeAndInvalidatesHandles() {
        var (w, root, a, a1, a2, b) = sampleTree()
        let destroyed = w.destroy(a)
        #expect(destroyed)
        #expect(!w.isAlive(a) && !w.isAlive(a1) && !w.isAlive(a2))
        #expect(w.isAlive(root) && w.isAlive(b))
        #expect(w.treeOrder() == [root, b])
        #expect(w.children(of: root) == [b])
        #expect(w.entityCount == 2)
    }

    @Test func destroyingARootRemovesItFromTheRoots() {
        var (w, root, _, _, _, _) = sampleTree()
        let other = w.spawn()
        w.setParent(other, to: nil)
        #expect(w.children(of: nil) == [root, other])
        w.destroy(root)
        #expect(w.children(of: nil) == [other])
        #expect(w.treeOrder() == [other])
    }

    @Test func entitiesWithoutChildOrderStayOutsideTheTree() {
        var w = World()
        let loose = w.spawn(Flag(value: 1))
        let node = w.spawn()
        w.setParent(node, to: nil)
        #expect(w.treeOrder() == [node])
        let destroyed = w.destroy(loose)   // fast path, without touching the hierarchy
        #expect(destroyed)
        #expect(w.treeOrder() == [node])
    }

    @Test func externalChangesToParentInvalidateTheCache() {
        var (w, _, a, a1, a2, b) = sampleTree()
        _ = w.treeOrder()
        w.insert(Parent(b), to: a1)               // outside `setParent`
        w.insert(ChildOrder(index: 0), to: a1)
        #expect(w.children(of: b) == [a1])
        #expect(w.children(of: a) == [a2])
        #expect(w.treeOrder().firstIndex(of: a1)! > w.treeOrder().firstIndex(of: b)!)
    }

    @Test func snapshotsKeepTheirOwnTreeOrder() {
        var (w, root, a, _, _, b) = sampleTree()
        var snapshot = w
        w.setParent(b, to: nil)
        #expect(snapshot.treeOrder().contains(b))
        #expect(snapshot.children(of: root) == [a, b])
        #expect(w.children(of: root) == [a])
    }

    @Test func enterTreeRunsEnterInPreOrderAndReadyInPostOrderExactlyOnce() {
        var (w, root, a, a1, a2, b) = sampleTree()
        final class Log: @unchecked Sendable { var enter: [Entity] = []; var ready: [Entity] = []; var lockedInside = false }
        let log = Log()
        w.enterTree(root, enter: { world, e in
            log.enter.append(e)
            if !world.canMutateHierarchy { log.lockedInside = true }
        }, ready: { _, e in log.ready.append(e) })
        #expect(log.enter == [root, a, a1, a2, b])           // parent before children
        #expect(log.ready == [a1, a2, a, b, root])           // children before parent
        #expect(log.lockedInside)
        #expect(w.canMutateHierarchy)

        // Entering again (e.g. reparent) runs `enter`, but `ready` only runs once per lifetime.
        let again = Log()
        w.enterTree(root, enter: { _, e in again.enter.append(e) }, ready: { _, e in again.ready.append(e) })
        #expect(again.enter.count == 5)
        #expect(again.ready.isEmpty)
    }

    @Test func enterTreeOnlyReadiesNewEntities() {
        var (w, root, a, _, _, _) = sampleTree()
        w.enterTree(root, enter: { _, _ in }, ready: { _, _ in })
        let late = w.spawn()
        w.setParent(late, to: a)
        var readied: [Entity] = []
        var tmp = readied
        w.enterTree(a, enter: { _, _ in }, ready: { _, e in tmp.append(e) })
        readied = tmp
        #expect(readied == [late])
    }
}
