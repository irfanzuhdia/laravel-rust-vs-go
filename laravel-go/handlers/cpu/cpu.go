package cpu

import (
	"go.laravel.com/web"

	"app/actions"
)

func Fib(*web.Request) *web.Response {
	return respond(actions.Fib(actions.FibN))
}

func Sieve(*web.Request) *web.Response {
	return respond(actions.CountPrimes(actions.SieveLimit))
}

func SHA256(*web.Request) *web.Response {
	return respond(actions.SHA256Chain(actions.SHARounds))
}

func JSON(*web.Request) *web.Response {
	return respond(actions.EncodeMembers(actions.JSONItems))
}

func respond(result any) *web.Response {
	return web.JSON(map[string]any{"result": result})
}
