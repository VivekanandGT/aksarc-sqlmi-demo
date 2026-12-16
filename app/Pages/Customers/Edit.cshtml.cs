using DemoApp.Data;
using DemoApp.Models;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace DemoApp.Pages.Customers;

public class EditModel(AppDbContext db) : PageModel
{
    [BindProperty(SupportsGet = true)] public int Id { get; set; }
    [BindProperty] public CustomerInput Input { get; set; } = new();

    public async Task<IActionResult> OnGetAsync()
    {
        var c = await db.Customers.FindAsync(Id);
        if (c is null) return NotFound();
        Input = CustomerInput.From(c);
        return Page();
    }

    public async Task<IActionResult> OnPostAsync()
    {
        if (!ModelState.IsValid) return Page();
        var c = await db.Customers.FindAsync(Id);
        if (c is null) return NotFound();

        Input.ApplyTo(c);
        await db.SaveChangesAsync();

        TempData["Msg"] = $"Customer {Id} updated.";
        return RedirectToPage("/Index");
    }
}
