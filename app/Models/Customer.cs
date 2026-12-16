using System.ComponentModel.DataAnnotations;

namespace DemoApp.Models;

// Maps to SalesLT.Customer in AdventureWorksLT.
public class Customer
{
    public int CustomerID { get; set; }
    public bool NameStyle { get; set; }
    public string? Title { get; set; }
    public string FirstName { get; set; } = "";
    public string? MiddleName { get; set; }
    public string LastName { get; set; } = "";
    public string? Suffix { get; set; }
    public string? CompanyName { get; set; }
    public string? SalesPerson { get; set; }
    public string? EmailAddress { get; set; }
    public string? Phone { get; set; }
    public string PasswordHash { get; set; } = "N/A";
    public string PasswordSalt { get; set; } = "N/A";
    public Guid Rowguid { get; set; }
    public DateTime ModifiedDate { get; set; }
}

// Form model: only the fields users may edit.
public class CustomerInput
{
    [StringLength(8)] public string? Title { get; set; }
    [Required, StringLength(50), Display(Name = "First name")] public string FirstName { get; set; } = "";
    [Required, StringLength(50), Display(Name = "Last name")] public string LastName { get; set; } = "";
    [StringLength(128), Display(Name = "Company")] public string? CompanyName { get; set; }
    [EmailAddress, StringLength(50), Display(Name = "Email")] public string? EmailAddress { get; set; }
    [StringLength(25)] public string? Phone { get; set; }
    [StringLength(256), Display(Name = "Sales person")] public string? SalesPerson { get; set; }

    public static CustomerInput From(Customer c) => new()
    {
        Title = c.Title, FirstName = c.FirstName, LastName = c.LastName,
        CompanyName = c.CompanyName, EmailAddress = c.EmailAddress,
        Phone = c.Phone, SalesPerson = c.SalesPerson
    };

    public void ApplyTo(Customer c)
    {
        c.Title = Title; c.FirstName = FirstName; c.LastName = LastName;
        c.CompanyName = CompanyName; c.EmailAddress = EmailAddress;
        c.Phone = Phone; c.SalesPerson = SalesPerson;
        c.ModifiedDate = DateTime.Now;
    }
}
