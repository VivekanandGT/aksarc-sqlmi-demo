using DemoApp.Data;
using DemoApp.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace DemoApp.Pages.Customers;

public class CreateModel(AppDbContext db) : PageModel
{
    [BindProperty] public CustomerInput Input { get; set; } = new();

    public void OnGet() { }

    public async Task<IActionResult> OnPostAsync()
    {
        if (!ModelState.IsValid) return Page();

        var c = new Customer
        {
            NameStyle = false,
            PasswordHash = "N/A",
            PasswordSalt = "N/A",
            Rowguid = Guid.NewGuid()
        };
        Input.ApplyTo(c);
        db.Customers.Add(c);
        await db.SaveChangesAsync();

        TempData["Msg"] = $"Customer {c.CustomerID} ({c.FirstName} {c.LastName}) added.";
        return RedirectToPage("/Index");
    }
}
