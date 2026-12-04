package actions

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"fmt"
)

const (
	FibN       = 30
	SieveLimit = 2_000_000
	SHARounds  = 20_000
	JSONItems  = 1_000
)

func Fib(n int) uint64 {
	if n < 2 {
		return uint64(n)
	}

	return Fib(n-1) + Fib(n-2)
}

func CountPrimes(limit int) int {
	composite := make([]bool, limit+1)
	count := 0

	for i := 2; i <= limit; i++ {
		if composite[i] {
			continue
		}
		count++

		for multiple := i * i; multiple <= limit; multiple += i {
			composite[multiple] = true
		}
	}

	return count
}

func SHA256Chain(rounds int) string {
	var digest [32]byte

	for range rounds {
		digest = sha256.Sum256(digest[:])
	}

	return hex.EncodeToString(digest[:])
}

type member struct {
	ID     uint64    `json:"id"`
	Name   string    `json:"name"`
	Email  string    `json:"email"`
	Score  uint64    `json:"score"`
	Active bool      `json:"active"`
	Tags   [3]string `json:"tags"`
}

func EncodeMembers(count uint64) int {
	members := make([]member, count)

	for id := range count {
		members[id] = member{
			ID:     id,
			Name:   fmt.Sprintf("Member %d", id),
			Email:  fmt.Sprintf("member%d@example.com", id),
			Score:  id * 7 % 1000,
			Active: id%2 == 0,
			Tags:   [3]string{"alpha", "beta", "gamma"},
		}
	}

	data, err := json.Marshal(members)
	if err != nil {
		return 0
	}

	return len(data)
}
