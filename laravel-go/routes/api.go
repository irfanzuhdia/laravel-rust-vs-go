package routes

import (
	laravel "go.laravel.com"
	"go.laravel.com/config"
	"go.laravel.com/routing"
	"go.laravel.com/web"

	"app/handlers/cpu"
)

func API(route *routing.Router, cfg *config.Config) {
	route.Get("/version", version)

	route.Get("/cpu/fib", cpu.Fib)
	route.Get("/cpu/sieve", cpu.Sieve)
	route.Get("/cpu/sha256", cpu.SHA256)
	route.Get("/cpu/json", cpu.JSON)
}

func version(*web.Request) *web.Response {
	return web.JSON(map[string]string{"laravel": laravel.Version})
}
