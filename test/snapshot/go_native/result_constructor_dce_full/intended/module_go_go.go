package main

func go___Go___chanMake(buffer int) any {
	return nil
}

func go___Go___chanTryRecv(channel any) *go___Result {
	return hx_recover_class_go___Result(nil)
}

func go___Go_newChan(buffer int) *go___Chan {
	channel := New_go___Chan()
	if buffer > 0 {
		channel.__hx_setBuffer(buffer)
	}
	return channel
}
