--!strict
-- Minimal signal so services can talk through explicit events instead of
-- shared global state (design doc, build rule 7). Handlers run in their own
-- thread, so one erroring handler can't break the others or the firer.

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal<T...> = {
	Connect: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Once: (self: Signal<T...>, handler: (T...) -> ()) -> Connection,
	Fire: (self: Signal<T...>, T...) -> (),
	DisconnectAll: (self: Signal<T...>) -> (),
}

local Signal = {}

function Signal.new<T...>(): Signal<T...>
	local handlers: { [Connection]: (T...) -> () } = {}

	local self = {} :: Signal<T...>

	function self.Connect(_: Signal<T...>, handler: (T...) -> ()): Connection
		local connection = {} :: Connection
		connection.Connected = true
		function connection.Disconnect(conn: Connection)
			conn.Connected = false
			handlers[conn] = nil
		end
		handlers[connection] = handler
		return connection
	end

	function self.Once(signal: Signal<T...>, handler: (T...) -> ()): Connection
		local connection: Connection
		connection = signal:Connect(function(...: T...)
			connection:Disconnect()
			handler(...)
		end)
		return connection
	end

	function self.Fire(_: Signal<T...>, ...: T...)
		for connection, handler in handlers do
			if connection.Connected then
				task.spawn(handler, ...)
			end
		end
	end

	function self.DisconnectAll(_: Signal<T...>)
		for connection in handlers do
			connection.Connected = false
		end
		table.clear(handlers)
	end

	return self
end

return Signal
