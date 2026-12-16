using DemoApp.Data;
using DemoApp.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.EntityFrameworkCore;

namespace DemoApp.Pages;

public class IndexModel(AppDbContext db) : PageModel
{
    public const int PageSize = 20;

    [BindProperty(SupportsGet = true, Name = "q")] public string? Q { get; set; }
    [BindProperty(SupportsGet = true, Name = "p")] public int P { get; set; } = 1;

    public List<Customer> Items { get; private set; } = [];
    public int Total { get; private set; }
    public string SqlServer { get; private set; } = "?";

    public async Task OnGetAsync()
    {
        var query = db.Customers.AsNoTracking();
        if (!string.IsNullOrWhiteSpace(Q))
        {
            var q = Q.Trim();
            query = query.Where(c => c.FirstName.Contains(q) || c.LastName.Contains(q)
                || (c.CompanyName != null && c.CompanyName.Contains(q))
                || (c.EmailAddress != null && c.EmailAddress.Contains(q)));
        }

        Total = await query.CountAsync();
        if (P < 1) P = 1;
        Items = await query.OrderByDescending(c => c.CustomerID)
            .Skip((P - 1) * PageSize).Take(PageSize).ToListAsync();

        // Shows which SQL MI pod is primary right now (changes after a failover).
        var names = await db.Database.SqlQueryRaw<string>("SELECT @@SERVERNAME AS [Value]").ToListAsync();
        SqlServer = names.FirstOrDefault() ?? "?";
    }
}
