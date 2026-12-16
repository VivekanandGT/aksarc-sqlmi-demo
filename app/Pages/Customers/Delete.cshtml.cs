using DemoApp.Data;
using DemoApp.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.EntityFrameworkCore;

namespace DemoApp.Pages.Customers;

public class DeleteModel(AppDbContext db) : PageModel
{
    [BindProperty(SupportsGet = true)] public int Id { get; set; }
    public Customer? Item { get; private set; }

    public async Task<IActionResult> OnGetAsync()
    {
        Item = await db.Customers.AsNoTracking().FirstOrDefaultAsync(c => c.CustomerID == Id);
        return Item is null ? NotFound() : Page();
    }

    public async Task<IActionResult> OnPostAsync()
    {
        // Customers with sales orders can't be deleted (foreign key); explain instead of failing.
        var orders = await db.Database
            .SqlQuery<int>($"SELECT COUNT(*) AS [Value] FROM SalesLT.SalesOrderHeader WHERE CustomerID = {Id}")
            .ToListAsync();
        if (orders.FirstOrDefault() > 0)
        {
            TempData["Err"] = $"Customer {Id} has sales orders and can't be deleted. Try a customer you added.";
            return RedirectToPage("/Index");
        }

        await db.Database.ExecuteSqlAsync($"DELETE FROM SalesLT.CustomerAddress WHERE CustomerID = {Id}");
        var deleted = await db.Customers.Where(c => c.CustomerID == Id).ExecuteDeleteAsync();

        TempData[deleted > 0 ? "Msg" : "Err"] = deleted > 0 ? $"Customer {Id} deleted." : $"Customer {Id} not found.";
        return RedirectToPage("/Index");
    }
}
