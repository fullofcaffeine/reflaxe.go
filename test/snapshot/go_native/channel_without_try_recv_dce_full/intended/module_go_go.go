package main

func go___Go___chanClose(channel any) {
}

func go___Go___chanMake(buffer int) any {
	return nil
}

func go___Go___chanRecv(channel any) any {
	return nil
}

func go___Go___chanRecvOr(channel any, defaultValue any) any {
	return defaultValue
}

func go___Go___chanSend(channel any, value any) {
}

func go___Go___chanTrySend(channel any, value any) bool {
	return false
}

func go___Go_newChan(buffer int) *go___Chan {
	channel := New_go___Chan()
	if buffer > 0 {
		channel.__hx_setBuffer(buffer)
	}
	return channel
}
