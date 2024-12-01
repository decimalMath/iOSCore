import Foundation

public class LRUCache<Key: Hashable, Value> {
    private class Node {
        let key: Key
        var value: Value
        var prev: Node?
        var next: Node?

        init(key: Key, value: Value) {
            self.key = key
            self.value = value
        }
    }

    private let capacity: Int
    private var cache = [Key: Node]()
    private var head: Node?
    private var tail: Node?
    private let cacheQueue = DispatchQueue(label: "com.lruCache.queue")  // Changed to serial queue

    public init(capacity: Int = 100) {
        precondition(capacity > 0, "Capacity must be greater than 0")
        self.capacity = capacity
    }

    public func get(_ key: Key) -> Value? {
        return cacheQueue.sync {
            guard let node = cache[key] else { return nil }
            moveToHead(node)
            return node.value
        }
    }

    public func set(_ key: Key, value: Value) {
        cacheQueue.sync {  // Changed to sync to ensure ordering
            if let node = self.cache[key] {
                node.value = value
                moveToHead(node)
            } else {
                let newNode = Node(key: key, value: value)
                cache[key] = newNode
                addNode(newNode)

                if cache.count > capacity {
                    if let tailNode = tail {
                        removeNode(tailNode)
                        cache.removeValue(forKey: tailNode.key)
                    }
                }
            }
        }
    }

    public func clear() {
        cacheQueue.sync {  // Changed to sync and removed weak self
            cache.removeAll()
            head = nil
            tail = nil
        }
    }

    private func addNode(_ node: Node) {
        node.next = head
        node.prev = nil

        if let headNode = head {
            headNode.prev = node
        }
        head = node

        if tail == nil {
            tail = node
        }
    }

    private func removeNode(_ node: Node) {
        let prevNode = node.prev
        let nextNode = node.next

        if let prevNode = prevNode {
            prevNode.next = nextNode
        } else {
            head = nextNode
        }

        if let nextNode = nextNode {
            nextNode.prev = prevNode
        } else {
            tail = prevNode
        }
    }

    private func moveToHead(_ node: Node) {
        removeNode(node)
        addNode(node)
    }
}
