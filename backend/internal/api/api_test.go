package api

// Pruebas de integración contra un Postgres real. Necesitan
// TEST_DATABASE_URL (ver README); sin ella se omiten.

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/budgetfy/backend/internal/auth"
	"github.com/budgetfy/backend/internal/db"
	"github.com/budgetfy/backend/internal/hub"
	"github.com/budgetfy/backend/internal/store"
)

// fakeGoogle acepta tokens "sub|email".
type fakeGoogle struct{}

func (fakeGoogle) Verify(_ context.Context, tok string) (auth.GoogleIdentity, error) {
	sub, email, ok := strings.Cut(tok, "|")
	if !ok {
		return auth.GoogleIdentity{}, errors.New("token falso inválido")
	}
	return auth.GoogleIdentity{Subject: sub, Email: email, Name: sub}, nil
}

type env struct {
	t   *testing.T
	srv *httptest.Server
	now time.Time
}

func setup(t *testing.T) *env {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL no definida")
	}
	ctx := context.Background()
	pool, err := db.Open(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	if _, err := pool.Exec(ctx, `DROP SCHEMA public CASCADE; CREATE SCHEMA public`); err != nil {
		t.Fatal(err)
	}
	if err := db.Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}
	e := &env{t: t, now: time.Date(2026, 11, 30, 12, 0, 0, 0, time.UTC)}
	s := &Server{
		Store:  store.Store{DB: pool},
		Google: fakeGoogle{},
		Tokens: auth.Tokens{
			Secret: []byte(strings.Repeat("s", 32)),
			TTL:    15 * time.Minute,
			Now:    func() time.Time { return e.now },
		},
		RefreshTTL: 30 * 24 * time.Hour,
		Hub:        hub.New(),
		Log:        slog.New(slog.NewTextHandler(io.Discard, nil)),
		Now:        func() time.Time { return e.now },
	}
	e.srv = httptest.NewServer(s.Routes())
	t.Cleanup(e.srv.Close)
	return e
}

func (e *env) do(method, path, token string, body any, out any) int {
	e.t.Helper()
	var r io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		r = bytes.NewReader(b)
	}
	req, _ := http.NewRequest(method, e.srv.URL+path, r)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		e.t.Fatal(err)
	}
	defer res.Body.Close()
	if out != nil && res.StatusCode < 300 && res.StatusCode != http.StatusNoContent {
		if err := json.NewDecoder(res.Body).Decode(out); err != nil {
			e.t.Fatal(err)
		}
	}
	return res.StatusCode
}

type sess struct {
	AccessToken  string     `json:"access_token"`
	RefreshToken string     `json:"refresh_token"`
	User         store.User `json:"user"`
}

func (e *env) login(sub string) sess {
	e.t.Helper()
	var s sess
	if c := e.do("POST", "/v1/auth/google", "", map[string]string{"id_token": sub + "|" + sub + "@mail.com"}, &s); c != 200 {
		e.t.Fatalf("login: %d", c)
	}
	return s
}

type pushOut struct {
	Results []store.PushResult `json:"results"`
}

type pullOut struct {
	Spaces  []store.Space    `json:"spaces"`
	Changes []store.Change   `json:"changes"`
	Cursors map[string]int64 `json:"cursors"`
	HasMore bool             `json:"has_more"`
}

func change(space, id string, at time.Time, data string) store.Change {
	return store.Change{
		SpaceID: space, Entity: "pantry_items", ID: id,
		Data: json.RawMessage(data), UpdatedAt: at,
	}
}

func (e *env) push(tok, device string, ch ...store.Change) []store.PushResult {
	e.t.Helper()
	var out pushOut
	if c := e.do("POST", "/v1/sync/push", tok, map[string]any{"device_id": device, "changes": ch}, &out); c != 200 {
		e.t.Fatalf("push: %d", c)
	}
	return out.Results
}

func (e *env) pull(tok string, cursors map[string]int64, limit int) pullOut {
	e.t.Helper()
	var out pullOut
	if c := e.do("POST", "/v1/sync/pull", tok, map[string]any{"cursors": cursors, "limit": limit}, &out); c != 200 {
		e.t.Fatalf("pull: %d", c)
	}
	return out
}

const (
	id1 = "11111111-1111-4111-8111-111111111111"
	id2 = "22222222-2222-4222-8222-222222222222"
	id3 = "33333333-3333-4333-8333-333333333333"
)

func TestLoginCreatesPersonalSpaceOnce(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	if a.User.PersonalSpaceID == "" || a.AccessToken == "" || a.RefreshToken == "" {
		t.Fatalf("sesión incompleta: %+v", a)
	}
	again := e.login("ana")
	if again.User.ID != a.User.ID || again.User.PersonalSpaceID != a.User.PersonalSpaceID {
		t.Fatal("el segundo login creó otro usuario o espacio")
	}
	if c := e.do("GET", "/v1/me", "", nil, nil); c != 401 {
		t.Fatalf("sin token: %d", c)
	}
	if c := e.do("POST", "/v1/auth/google", "", map[string]string{"id_token": "basura"}, nil); c != 401 {
		t.Fatalf("token inválido: %d", c)
	}
}

func TestRefreshRotatesAndDetectsReuse(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	var r1 sess
	if c := e.do("POST", "/v1/auth/refresh", "", map[string]string{"refresh_token": a.RefreshToken}, &r1); c != 200 {
		t.Fatalf("refresh: %d", c)
	}
	if r1.RefreshToken == a.RefreshToken {
		t.Fatal("el refresh token no rotó")
	}
	// Reusar el viejo revoca la sesión entera, incluido el nuevo.
	if c := e.do("POST", "/v1/auth/refresh", "", map[string]string{"refresh_token": a.RefreshToken}, nil); c != 401 {
		t.Fatalf("reuso: %d", c)
	}
	if c := e.do("POST", "/v1/auth/refresh", "", map[string]string{"refresh_token": r1.RefreshToken}, nil); c != 401 {
		t.Fatalf("tras reuso el nuevo debió quedar revocado: %d", c)
	}
	// Otra sesión (otro login) sigue viva.
	b := e.login("ana")
	if c := e.do("POST", "/v1/auth/logout", "", map[string]string{"refresh_token": b.RefreshToken}, nil); c != 204 {
		t.Fatalf("logout: %d", c)
	}
	if c := e.do("POST", "/v1/auth/refresh", "", map[string]string{"refresh_token": b.RefreshToken}, nil); c != 401 {
		t.Fatalf("tras logout: %d", c)
	}
}

func TestPushPullLastWriteWins(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	sp := a.User.PersonalSpaceID
	t0 := e.now.Add(-time.Hour)

	res := e.push(a.AccessToken, "tel-1", change(sp, id1, t0, `{"qty":1}`), change(sp, id2, t0, `{"qty":2}`))
	if res[0].Status != "ok" || res[1].Status != "ok" {
		t.Fatalf("push inicial: %+v", res)
	}
	// Reenviar lo mismo (sin señal se reintenta) no duplica: stale.
	if r := e.push(a.AccessToken, "tel-1", change(sp, id1, t0, `{"qty":1}`)); r[0].Status != "stale" {
		t.Fatalf("reenvío: %+v", r)
	}
	// Edición más vieja desde otro teléfono: pierde.
	if r := e.push(a.AccessToken, "tel-2", change(sp, id1, t0.Add(-time.Minute), `{"qty":9}`)); r[0].Status != "stale" {
		t.Fatalf("edición vieja: %+v", r)
	}
	// Más nueva: gana.
	if r := e.push(a.AccessToken, "tel-2", change(sp, id1, t0.Add(time.Minute), `{"qty":5}`)); r[0].Status != "ok" {
		t.Fatalf("edición nueva: %+v", r)
	}
	// Borrado (lápida).
	del := store.Change{SpaceID: sp, Entity: "pantry_items", ID: id2, Deleted: true, UpdatedAt: t0.Add(2 * time.Minute)}
	if r := e.push(a.AccessToken, "tel-2", del); r[0].Status != "ok" {
		t.Fatalf("borrado: %+v", r)
	}

	all := e.pull(a.AccessToken, nil, 0)
	if len(all.Changes) != 2 {
		t.Fatalf("pull: %+v", all.Changes)
	}
	byID := map[string]store.Change{}
	for _, c := range all.Changes {
		byID[c.ID] = c
	}
	if string(byID[id1].Data) != `{"qty":5}` {
		t.Fatalf("ganó el valor equivocado: %s", byID[id1].Data)
	}
	if !byID[id2].Deleted {
		t.Fatal("el borrado no se propagó")
	}
	// Con el cursor no vuelve a bajar nada.
	if again := e.pull(a.AccessToken, all.Cursors, 0); len(again.Changes) != 0 {
		t.Fatalf("pull con cursor repitió cambios: %+v", again.Changes)
	}
}

func TestPushValidationAndPermissions(t *testing.T) {
	e := setup(t)
	a, b := e.login("ana"), e.login("beto")
	r := e.push(b.AccessToken, "tel", change(a.User.PersonalSpaceID, id1, e.now, `{"x":1}`))
	if r[0].Status != "forbidden" {
		t.Fatalf("escribir en espacio ajeno: %+v", r)
	}
	r = e.push(a.AccessToken, "tel",
		change(a.User.PersonalSpaceID, "no-es-uuid", e.now, `{}`),
		change(a.User.PersonalSpaceID, id2, e.now.Add(48*time.Hour), `{}`),
		change(a.User.PersonalSpaceID, id3, e.now, `[1,2]`),
	)
	for i, x := range r {
		if x.Status != "invalid" {
			t.Fatalf("cambio %d debió ser inválido: %+v", i, x)
		}
	}
	if got := e.pull(b.AccessToken, nil, 0); len(got.Changes) != 0 {
		t.Fatal("beto ve datos de ana")
	}
}

func TestSharedSpaceCollaboration(t *testing.T) {
	e := setup(t)
	a, b := e.login("ana"), e.login("beto")
	var sp store.Space
	if c := e.do("POST", "/v1/spaces", a.AccessToken, map[string]string{"name": "Despensa Walmart"}, &sp); c != 201 {
		t.Fatalf("crear espacio: %d", c)
	}
	e.push(a.AccessToken, "tel-ana", change(sp.ID, id1, e.now, `{"name":"Huevo"}`))

	// Beto no puede invitar ni escribir antes de unirse.
	if c := e.do("POST", "/v1/spaces/"+sp.ID+"/invites", b.AccessToken, nil, nil); c != 403 {
		t.Fatalf("invitar sin ser dueño: %d", c)
	}
	var inv struct{ Code string }
	if c := e.do("POST", "/v1/spaces/"+sp.ID+"/invites", a.AccessToken, nil, &inv); c != 201 {
		t.Fatalf("invitar: %d", c)
	}
	if c := e.do("POST", "/v1/invites/"+inv.Code+"/accept", b.AccessToken, nil, nil); c != 200 {
		t.Fatalf("aceptar: %d", c)
	}
	// Beto baja la lista completa (su cursor del espacio nuevo empieza en 0)
	// aunque ya tenía cursor de su espacio personal.
	got := e.pull(b.AccessToken, map[string]int64{b.User.PersonalSpaceID: 999}, 0)
	if len(got.Changes) != 1 || got.Changes[0].ID != id1 || len(got.Spaces) != 2 {
		t.Fatalf("beto no ve la despensa: %+v", got)
	}
	// Beto agrega un producto y Ana lo ve.
	if r := e.push(b.AccessToken, "tel-beto", change(sp.ID, id2, e.now, `{"name":"Leche"}`)); r[0].Status != "ok" {
		t.Fatalf("beto escribe: %+v", r)
	}
	anaCur := map[string]int64{sp.ID: got.Cursors[sp.ID]}
	seen := e.pull(a.AccessToken, anaCur, 0)
	if len(seen.Changes) != 1 || seen.Changes[0].ID != id2 || seen.Changes[0].UpdatedBy != b.User.ID {
		t.Fatalf("ana no ve lo de beto: %+v", seen.Changes)
	}
	// Ana no puede salirse de su propio espacio; Beto sí.
	if c := e.do("DELETE", "/v1/spaces/"+sp.ID+"/members/"+a.User.ID, a.AccessToken, nil, nil); c != 403 {
		t.Fatalf("dueño saliéndose: %d", c)
	}
	if c := e.do("DELETE", "/v1/spaces/"+sp.ID+"/members/"+b.User.ID, b.AccessToken, nil, nil); c != 204 {
		t.Fatalf("salirse: %d", c)
	}
	if r := e.push(b.AccessToken, "tel-beto", change(sp.ID, id3, e.now, `{}`)); r[0].Status != "forbidden" {
		t.Fatalf("tras salir aún escribe: %+v", r)
	}
}

func TestPullPagination(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	sp := a.User.PersonalSpaceID
	var ch []store.Change
	for i := range 5 {
		ch = append(ch, change(sp, fmt.Sprintf("00000000-0000-4000-8000-%012d", i), e.now, `{}`))
	}
	e.push(a.AccessToken, "tel", ch...)
	cur := map[string]int64{}
	total := 0
	for range 10 {
		p := e.pull(a.AccessToken, cur, 2)
		total += len(p.Changes)
		cur = p.Cursors
		if !p.HasMore {
			break
		}
	}
	if total != 5 {
		t.Fatalf("paginación bajó %d de 5", total)
	}
}

func TestEventsNotifyMembers(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	req, _ := http.NewRequest("GET", e.srv.URL+"/v1/events", nil)
	req.Header.Set("Authorization", "Bearer "+a.AccessToken)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	if res.Header.Get("Content-Type") != "text/event-stream" {
		t.Fatalf("content-type: %s", res.Header.Get("Content-Type"))
	}
	lines := make(chan string, 10)
	go func() {
		sc := bufio.NewScanner(res.Body)
		for sc.Scan() {
			lines <- sc.Text()
		}
	}()
	<-lines // ": ok"
	e.push(a.AccessToken, "tel", change(a.User.PersonalSpaceID, id1, e.now, `{}`))
	timeout := time.After(3 * time.Second)
	for {
		select {
		case l := <-lines:
			if strings.HasPrefix(l, "data: ") && strings.Contains(l, a.User.PersonalSpaceID) {
				return
			}
		case <-timeout:
			t.Fatal("no llegó el aviso")
		}
	}
}

func TestAccessTokenExpires(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	if c := e.do("GET", "/v1/me", a.AccessToken, nil, nil); c != 200 {
		t.Fatalf("token vigente: %d", c)
	}
	e.now = e.now.Add(16 * time.Minute)
	if c := e.do("GET", "/v1/me", a.AccessToken, nil, nil); c != 401 {
		t.Fatalf("token vencido: %d", c)
	}
	var r sess
	if c := e.do("POST", "/v1/auth/refresh", "", map[string]string{"refresh_token": a.RefreshToken}, &r); c != 200 {
		t.Fatalf("refresh: %d", c)
	}
	if c := e.do("GET", "/v1/me", r.AccessToken, nil, nil); c != 200 {
		t.Fatalf("token renovado: %d", c)
	}
}

func TestDeleteAccountRemovesData(t *testing.T) {
	e := setup(t)
	a := e.login("ana")
	e.push(a.AccessToken, "tel", change(a.User.PersonalSpaceID, id1, e.now, `{}`))
	if c := e.do("DELETE", "/v1/me", a.AccessToken, nil, nil); c != 204 {
		t.Fatalf("borrar cuenta: %d", c)
	}
	if c := e.do("GET", "/v1/me", a.AccessToken, nil, nil); c != 404 {
		t.Fatalf("cuenta borrada aún existe: %d", c)
	}
	if c := e.do("POST", "/v1/auth/refresh", "", map[string]string{"refresh_token": a.RefreshToken}, nil); c != 401 {
		t.Fatalf("refresh tras borrar: %d", c)
	}
	// Volver a entrar crea una cuenta nueva y vacía.
	n := e.login("ana")
	if got := e.pull(n.AccessToken, nil, 0); len(got.Changes) != 0 {
		t.Fatal("la cuenta nueva trae datos viejos")
	}
}

func TestUsernames(t *testing.T) {
	e := setup(t)
	a, b := e.login("ana"), e.login("beto")
	var out struct{ Username string }
	if c := e.do("PUT", "/v1/me/username", a.AccessToken, map[string]string{"username": "@Ana_1"}, &out); c != 200 || out.Username != "ana_1" {
		t.Fatalf("username: %d %q", c, out.Username)
	}
	if c := e.do("PUT", "/v1/me/username", b.AccessToken, map[string]string{"username": "ANA_1"}, nil); c != 409 {
		t.Fatalf("username repetido: %d", c)
	}
	for _, bad := range []string{"ab", "con espacio", ".punto", "ñandú", strings.Repeat("x", 21)} {
		if c := e.do("PUT", "/v1/me/username", b.AccessToken, map[string]string{"username": bad}, nil); c != 400 {
			t.Errorf("%q debió rechazarse: %d", bad, c)
		}
	}
	var found store.PublicUser
	if c := e.do("GET", "/v1/users/@ana_1", b.AccessToken, nil, &found); c != 200 || found.ID != a.User.ID {
		t.Fatalf("buscar: %d %+v", c, found)
	}
	var me store.User
	e.do("GET", "/v1/me", a.AccessToken, nil, &me)
	if me.Username != "ana_1" {
		t.Fatalf("/me sin username: %+v", me)
	}
}

func TestInviteByUsername(t *testing.T) {
	e := setup(t)
	a, b, c := e.login("ana"), e.login("beto"), e.login("carla")
	e.do("PUT", "/v1/me/username", a.AccessToken, map[string]string{"username": "ana"}, nil)
	e.do("PUT", "/v1/me/username", b.AccessToken, map[string]string{"username": "beto"}, nil)
	e.do("PUT", "/v1/me/username", c.AccessToken, map[string]string{"username": "carla"}, nil)
	var sp store.Space
	e.do("POST", "/v1/spaces", a.AccessToken, map[string]string{"name": "Despensa"}, &sp)
	e.push(a.AccessToken, "tel-ana", change(sp.ID, id1, e.now, `{"name":"Huevo"}`))

	// Beto escucha avisos para ver que le llega la invitación.
	req, _ := http.NewRequest("GET", e.srv.URL+"/v1/events", nil)
	req.Header.Set("Authorization", "Bearer "+b.AccessToken)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	lines := make(chan string, 10)
	go func() {
		sc := bufio.NewScanner(res.Body)
		for sc.Scan() {
			lines <- sc.Text()
		}
	}()
	<-lines

	path := "/v1/spaces/" + sp.ID + "/members"
	if code := e.do("POST", path, b.AccessToken, map[string]string{"username": "carla"}, nil); code != 403 {
		t.Fatalf("invitar sin ser dueño: %d", code)
	}
	if code := e.do("POST", path, a.AccessToken, map[string]string{"username": "ana"}, nil); code != 403 {
		t.Fatalf("invitarse a sí mismo: %d", code)
	}
	if code := e.do("POST", path, a.AccessToken, map[string]string{"username": "nadie"}, nil); code != 404 {
		t.Fatalf("usuario inexistente: %d", code)
	}
	var inv store.MemberInvite
	if code := e.do("POST", path, a.AccessToken, map[string]string{"username": "@Beto"}, &inv); code != 201 {
		t.Fatalf("invitar: %d", code)
	}
	// Repetir la invitación devuelve la misma.
	var again store.MemberInvite
	e.do("POST", path, a.AccessToken, map[string]string{"username": "beto"}, &again)
	if again.ID != inv.ID {
		t.Fatal("se duplicó la invitación pendiente")
	}
	timeout := time.After(3 * time.Second)
wait:
	for {
		select {
		case l := <-lines:
			if l == "event: invite" {
				break wait
			}
		case <-timeout:
			t.Fatal("no llegó el aviso de invitación")
		}
	}

	// Pendiente: aún no es miembro.
	if r := e.push(b.AccessToken, "tel-beto", change(sp.ID, id2, e.now, `{}`)); r[0].Status != "forbidden" {
		t.Fatalf("escribe antes de aceptar: %+v", r)
	}
	var pending struct{ Invites []store.MemberInvite }
	e.do("GET", "/v1/member-invites", b.AccessToken, nil, &pending)
	if len(pending.Invites) != 1 || pending.Invites[0].From.Username != "ana" || pending.Invites[0].SpaceName != "Despensa" {
		t.Fatalf("pendientes: %+v", pending)
	}
	// Ana no puede aceptar por Beto.
	if code := e.do("POST", "/v1/member-invites/"+inv.ID+"/accept", a.AccessToken, nil, nil); code != 404 {
		t.Fatalf("aceptar ajena: %d", code)
	}
	if code := e.do("POST", "/v1/member-invites/"+inv.ID+"/accept", b.AccessToken, nil, nil); code != 200 {
		t.Fatalf("aceptar: %d", code)
	}
	if got := e.pull(b.AccessToken, nil, 0); len(got.Changes) != 1 {
		t.Fatalf("beto no ve la despensa: %+v", got.Changes)
	}
	if code := e.do("POST", path, a.AccessToken, map[string]string{"username": "beto"}, nil); code != 409 {
		t.Fatalf("invitar a quien ya es miembro: %d", code)
	}

	// Carla rechaza: no entra.
	var invC store.MemberInvite
	e.do("POST", path, a.AccessToken, map[string]string{"username": "carla"}, &invC)
	if code := e.do("POST", "/v1/member-invites/"+invC.ID+"/decline", c.AccessToken, nil, nil); code != 200 {
		t.Fatalf("rechazar: %d", code)
	}
	if r := e.push(c.AccessToken, "tel-carla", change(sp.ID, id3, e.now, `{}`)); r[0].Status != "forbidden" {
		t.Fatalf("carla entró tras rechazar: %+v", r)
	}
	e.do("GET", "/v1/member-invites", c.AccessToken, nil, &pending)
	if len(pending.Invites) != 0 {
		t.Fatal("la invitación rechazada sigue pendiente")
	}
	// Responder dos veces no hace nada.
	if code := e.do("POST", "/v1/member-invites/"+invC.ID+"/accept", c.AccessToken, nil, nil); code != 404 {
		t.Fatalf("aceptar tras rechazar: %d", code)
	}
}
