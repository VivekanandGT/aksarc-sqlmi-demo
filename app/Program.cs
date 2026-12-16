using DemoApp;
using DemoApp.Data;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.OpenIdConnect;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.EntityFrameworkCore;
using Microsoft.Identity.Web;
using Microsoft.Identity.Web.UI;

var builder = WebApplication.CreateBuilder(args);

var conn = builder.Configuration.GetConnectionString("Sql")
    ?? throw new InvalidOperationException("ConnectionStrings__Sql is not set.");

// SQL MI Business Critical: on failover the primary moves to another pod.
// Retry-on-failure lets in-flight requests survive the switch.
builder.Services.AddDbContext<AppDbContext>(o =>
    o.UseSqlServer(conn, sql => sql.EnableRetryOnFailure(
        maxRetryCount: 10, maxRetryDelay: TimeSpan.FromSeconds(5), errorNumbersToAdd: null)));

// Shared key ring in SQL so sign-in cookies work on every replica.
builder.Services.AddDataProtection()
    .SetApplicationName("anunta-demo-app")
    .PersistKeysToDbContext<AppDbContext>();

// Microsoft Entra ID sign-in.
builder.Services.AddAuthentication(OpenIdConnectDefaults.AuthenticationScheme)
    .AddMicrosoftIdentityWebApp(builder.Configuration.GetSection("AzureAd"));

// Entra app roles can arrive as "roles" or as the mapped ClaimTypes.Role; accept both.
builder.Services.AddTransient<IClaimsTransformation, RoleClaimsTransformation>();

builder.Services.AddAuthorization(o =>
{
    o.FallbackPolicy = new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build();
    o.AddPolicy("CanEdit", p => p.RequireRole("Editor"));
});

builder.Services.AddRazorPages(o =>
{
    o.Conventions.AuthorizeFolder("/Customers", "CanEdit");
}).AddMicrosoftIdentityUI();

builder.Services.AddHealthChecks();

var app = builder.Build();

app.UseExceptionHandler("/Error");
app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();

app.MapHealthChecks("/healthz").AllowAnonymous();

// Read-only JSON API for Power BI (Get Data > Web, header x-api-key).
app.MapGet("/api/customers", async (HttpContext ctx, AppDbContext db, IConfiguration cfg) =>
{
    var key = cfg["ApiKey"];
    if (string.IsNullOrEmpty(key) || ctx.Request.Headers["x-api-key"].ToString() != key)
        return Results.Unauthorized();

    var rows = await db.Customers.AsNoTracking()
        .OrderBy(c => c.CustomerID)
        .Select(c => new
        {
            c.CustomerID, c.Title, c.FirstName, c.LastName, c.CompanyName,
            c.EmailAddress, c.Phone, c.SalesPerson, c.ModifiedDate
        })
        .ToListAsync();
    return Results.Ok(rows);
}).AllowAnonymous();

app.MapRazorPages();
app.MapControllers();

app.Run();
